#if os(macOS)
import Foundation

/// Tab counts reported by the PulseHUD Firefox extension. No titles or addresses are sent.
nonisolated struct FirefoxSnapshot: Codable, Equatable, Sendable {
    struct Container: Codable, Equatable, Sendable, Identifiable {
        var name: String
        /// A `#rrggbb` colour.
        var color: String
        var tabs: Int
        var sleeping: Int

        var id: String { name + color }
    }

    var total: Int
    var sleeping: Int
    var containers: [Container]

    /// Adds up several Firefox profiles, joining containers that look the same.
    static func merged(_ snapshots: [FirefoxSnapshot]) -> FirefoxSnapshot {
        var containers: [Container] = []
        for container in snapshots.flatMap(\.containers) {
            if let index = containers.firstIndex(where: { $0.id == container.id }) {
                containers[index].tabs += container.tabs
                containers[index].sleeping += container.sleeping
            } else {
                containers.append(container)
            }
        }
        return FirefoxSnapshot(
            total: snapshots.reduce(0) { $0 + $1.total },
            sleeping: snapshots.reduce(0) { $0 + $1.sleeping },
            containers: containers
        )
    }
}

/// What the extension sends.
nonisolated enum FirefoxMessage: Equatable {
    case snapshot(FirefoxSnapshot)
    case result(command: String, count: Int)

    init?(_ data: Data) {
        struct Envelope: Decodable {
            var type: String
            var command: String?
            var count: Int?
        }
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: data) else { return nil }
        switch envelope.type {
        case "snapshot":
            guard let snapshot = try? decoder.decode(FirefoxSnapshot.self, from: data) else { return nil }
            self = .snapshot(snapshot)
        case "result":
            guard let command = envelope.command, let count = envelope.count else { return nil }
            self = .result(command: command, count: count)
        default:
            return nil
        }
    }
}
#endif
