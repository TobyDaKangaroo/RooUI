#if os(macOS)
import Foundation
import Network
import Observation

/// A WebSocket server on this Mac only, which the Firefox extension connects to.
///
/// Web pages can also open sockets to localhost, so only extension origins are accepted.
@Observable
final class FirefoxBridgeManager {
    enum Command: String {
        case suspend, group
    }

    static let port: NWEndpoint.Port = 8765
    private static let maximumConnections = 4

    private(set) var snapshot: FirefoxSnapshot?
    private(set) var isConnected = false
    /// What the last command did, or why the server is not running.
    private(set) var message: String?

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [ObjectIdentifier: NWConnection] = [:]
    @ObservationIgnored private var snapshots: [ObjectIdentifier: FirefoxSnapshot] = [:]

    func start() {
        guard listener == nil else { return }

        let webSocket = NWProtocolWebSocket.Options()
        webSocket.autoReplyPing = true
        webSocket.maximumMessageSize = 1 << 20
        webSocket.setClientRequestHandler(.main) { @Sendable _, headers in
            let allowed = headers.contains { Self.isAllowed(header: $0.name, value: $0.value) }
            return NWProtocolWebSocket.Response(status: allowed ? .accept : .reject, subprotocol: nil)
        }
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
        // Loopback only: nothing else on the network can reach it.
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: Self.port)
        parameters.allowLocalEndpointReuse = true

        do {
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { @Sendable [weak self] state in
                MainActor.assumeIsolated { self?.listenerChanged(state) }
            }
            listener.newConnectionHandler = { @Sendable [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            retry(after: error)
        }
    }

    func send(_ command: Command) {
        message = nil
        let data = Data(#"{"type":"command","command":"\#(command.rawValue)"}"#.utf8)
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "command", metadata: [metadata])
        for connection in connections.values {
            connection.send(content: data, contentContext: context, completion: .idempotent)
        }
    }

    nonisolated static func isAllowed(header: String, value: String) -> Bool {
        header.lowercased() == "origin" && value.hasPrefix("moz-extension://")
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            message = nil
        case .failed(let error):
            retry(after: error)
        default:
            break
        }
    }

    private func retry(after error: Error) {
        listener?.cancel()
        listener = nil
        message = "Port 8765 is unavailable. Trying again…"
        Task {
            try? await Task.sleep(for: .seconds(5))
            start()
        }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maximumConnections else {
            connection.cancel()
            return
        }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { @Sendable [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    self?.isConnected = true
                    self?.receive(on: id)
                case .failed, .cancelled, .waiting:
                    self?.drop(id)
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func receive(on id: ObjectIdentifier) {
        connections[id]?.receiveMessage { @Sendable [weak self] data, context, _, error in
            MainActor.assumeIsolated {
                let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                let isClosing = (metadata as? NWProtocolWebSocket.Metadata)?.opcode == .close
                guard error == nil, !isClosing, context != nil else {
                    self?.drop(id)
                    return
                }
                if let data { self?.handle(data, from: id) }
                self?.receive(on: id)
            }
        }
    }

    private func handle(_ data: Data, from id: ObjectIdentifier) {
        switch FirefoxMessage(data) {
        case .snapshot(let new):
            snapshots[id] = new
            snapshot = .merged(Array(snapshots.values))
        case .result(let command, let count):
            let tabs = count == 1 ? "tab" : "tabs"
            message = command == Command.suspend.rawValue ? "Suspended \(count) \(tabs)" : "Moved \(count) \(tabs)"
        case nil:
            break
        }
    }

    private func drop(_ id: ObjectIdentifier) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        connection.cancel()
        snapshots[id] = nil
        isConnected = !connections.isEmpty
        snapshot = snapshots.isEmpty ? nil : .merged(Array(snapshots.values))
    }
}
#endif
