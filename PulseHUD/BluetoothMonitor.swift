#if os(macOS)
import CoreBluetooth
import IOBluetooth
import Observation

nonisolated struct BluetoothDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let battery: Int?
    let symbol: String
}

/// Parsing and matching for the battery levels that IOBluetooth does not expose.
nonisolated enum AccessoryBattery {
    struct Reading: Equatable, Sendable {
        var name: String?
        var address: String?
        var percent: Int
    }

    /// Lines look like ` -Magic Mouse (id=123)\t80%; discharging; present: true`.
    static func parsePmset(_ output: String) -> [Reading] {
        output.split(separator: "\n").compactMap { line in
            guard let match = line.firstMatch(of: /^\s*-(.+?) \(id=\d+\)\s+(\d+)%/),
                  !match.1.hasPrefix("InternalBattery"),
                  let percent = Int(match.2) else { return nil }
            return Reading(name: String(match.1), percent: percent)
        }
    }

    static func parseIoreg(_ output: String) -> [Reading] {
        output.components(separatedBy: "+-o ").compactMap { block in
            guard let match = block.firstMatch(of: /"BatteryPercent" = (\d+)/),
                  let percent = Int(match.1) else { return nil }
            return Reading(
                name: block.firstMatch(of: /"Product" = "([^"]*)"/).map { String($0.1) },
                address: block.firstMatch(of: /"DeviceAddress" = "([^"]*)"/).map { String($0.1) },
                percent: percent
            )
        }
    }

    /// Matches by address first, then by name. Earbuds report each side separately,
    /// so the lowest level wins and the charging case is ignored.
    static func percent(name: String, address: String, in readings: [Reading]) -> Int? {
        func plain(_ address: String) -> String {
            address.lowercased().filter(\.isHexDigit)
        }
        if let match = readings.first(where: { $0.address.map(plain) == plain(address) }) {
            return match.percent
        }
        return readings
            .filter { reading in
                guard let other = reading.name?.lowercased() else { return false }
                return other.hasPrefix(name.lowercased()) && !other.hasSuffix("case")
            }
            .map(\.percent)
            .min()
    }

    /// `major` and `minor` are the Bluetooth class-of-device fields.
    static func symbol(name: String, major: UInt32, minor: UInt32) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if name.contains("mouse") { return "computermouse" }
        if name.contains("keyboard") || name.contains("keys") { return "keyboard" }
        if name.contains("controller") || name.contains("gamepad") { return "gamecontroller" }
        if name.contains("speaker") { return "hifispeaker" }

        switch major {
        case 0x02: return "iphone"
        case 0x04: return "headphones"
        case 0x05:
            if minor & 0x0F == 0x01 || minor & 0x0F == 0x02 { return "gamecontroller" }
            if minor & 0x10 != 0 { return "keyboard" }
            if minor & 0x20 != 0 { return "computermouse" }
        default: break
        }
        return "dot.radiowaves.left.and.right"
    }

    /// Runs the system tools off the main actor and returns everything they report.
    @concurrent static func readAll() async -> [Reading] {
        parsePmset(run("/usr/bin/pmset", ["-g", "accps"]))
            + parseIoreg(run("/usr/sbin/ioreg", ["-r", "-l", "-n", "AppleDeviceManagementHIDEventService", "-k", "BatteryPercent"]))
    }

    static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        // Drain the pipe before waiting, so a long output cannot stall the child.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

@Observable
final class BluetoothMonitor {
    private(set) var devices: [BluetoothDevice] = []
    private(set) var isDenied = false

    @ObservationIgnored var pollInterval = Duration.seconds(10)

    /// Refreshes until the surrounding task is cancelled.
    func run() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: pollInterval, tolerance: .seconds(1))
        }
    }

    private func refresh() async {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        isDenied = CBManager.authorization == .denied || CBManager.authorization == .restricted
        let connected = paired.filter { $0.isConnected() }
        let readings = connected.isEmpty ? [] : await AccessoryBattery.readAll()

        devices = connected.map { device in
            let name = device.nameOrAddress ?? "Unknown device"
            let address = device.addressString ?? name
            return BluetoothDevice(
                id: address,
                name: name,
                battery: AccessoryBattery.percent(name: name, address: address, in: readings),
                symbol: AccessoryBattery.symbol(name: name, major: device.deviceClassMajor, minor: device.deviceClassMinor)
            )
        }
    }
}
#endif
