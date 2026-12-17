#if os(macOS)
import Foundation
import IOKit

/// Power being drawn from the battery, averaged over recent readings.
nonisolated struct DrainRate: Equatable, Sendable {
    var watts: Double
    var percentPerHour: Double
    /// True when it comes from the load measured on wall power, before the first battery reading.
    var isEstimate = false
}

/// Keeps a rolling five-minute window of battery readings.
///
/// macOS refreshes these values only about once a minute, and for up to a minute after
/// unplugging it still reports the old charging current. The system load seen while
/// plugged in fills that gap.
nonisolated struct DrainTracker {
    struct Sample {
        var date: Date
        /// Negative while discharging.
        var milliamps: Double
        var millivolts: Double
        /// Full-charge capacity in mAh.
        var capacity: Double
        /// When macOS last refreshed the values.
        var stamp: Int64
        /// What the whole Mac is consuming, on either power source. Apple silicon only.
        var systemMilliwatts: Double?
        var designCapacity: Double?
        /// The capacity macOS rates the battery at, which health is based on.
        var nominalCapacity: Double?
        var cycleCount: Int?
        /// Not every Mac reports a battery temperature.
        var celsius: Double?

        /// Positive while charging, negative while draining.
        var watts: Double { milliamps * millivolts / 1_000_000 }

        var healthPercent: Int? {
            guard let designCapacity, designCapacity > 0 else { return nil }
            return min(100, Int(((nominalCapacity ?? capacity) / designCapacity * 100).rounded()))
        }
    }

    static let window: TimeInterval = 5 * 60
    private var samples: [Sample] = []
    private var lastStamp: Int64?
    private var wallLoad: (watts: Double, millivolts: Double, capacity: Double)?

    mutating func add(_ sample: Sample, isPluggedIn: Bool) {
        if isPluggedIn {
            samples = []
            lastStamp = sample.stamp
            if let load = sample.systemMilliwatts, load > 0, sample.millivolts > 0, sample.capacity > 0 {
                wallLoad = (load / 1000, sample.millivolts, sample.capacity)
            }
            return
        }
        samples.removeAll { sample.date.timeIntervalSince($0.date) > Self.window }
        // Count each refresh once, however often it is polled.
        guard sample.stamp != lastStamp || samples.isEmpty else { return }
        lastStamp = sample.stamp
        // A positive current on battery is left over from charging.
        if sample.milliamps < 0, sample.capacity > 0 {
            samples.append(sample)
        }
    }

    var average: DrainRate? {
        guard !samples.isEmpty else {
            return wallLoad.map { load in
                let wattHours = load.capacity * load.millivolts / 1_000_000
                return DrainRate(watts: load.watts, percentPerHour: load.watts / wattHours * 100, isEstimate: true)
            }
        }
        let count = Double(samples.count)
        return DrainRate(
            watts: samples.map { abs($0.milliamps) * $0.millivolts / 1_000_000 }.reduce(0, +) / count,
            percentPerHour: samples.map { abs($0.milliamps) / $0.capacity * 100 }.reduce(0, +) / count
        )
    }

    /// Reads the battery's current draw from the IO registry.
    static func readSample(now: Date = .now) -> Sample? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        func number(_ key: String) -> Int64? {
            (property(key) as? NSNumber)?.int64Value
        }
        // Newer macOS nests the raw capacity inside BatteryData.
        let batteryData = property("BatteryData") as? [String: Any]
        func capacityValue(_ key: String) -> Double? {
            ((batteryData?[key] as? NSNumber)?.int64Value ?? number(key)).map(Double.init)
        }
        let nested = batteryData?["AppleRawMaxCapacity"] as? NSNumber
        let telemetry = property("PowerTelemetryData") as? [String: Any]
        guard let milliamps = number("InstantAmperage"),
              let millivolts = number("Voltage"),
              let capacity = nested?.int64Value ?? number("AppleRawMaxCapacity") else { return nil }
        return Sample(
            date: now,
            milliamps: Double(milliamps),
            millivolts: Double(millivolts),
            capacity: Double(capacity),
            stamp: number("UpdateTime") ?? Int64(now.timeIntervalSince1970),
            systemMilliwatts: (telemetry?["SystemLoad"] as? NSNumber).map { Double($0.int64Value) },
            designCapacity: capacityValue("DesignCapacity"),
            nominalCapacity: capacityValue("NominalChargeCapacity"),
            cycleCount: number("CycleCount").map(Int.init),
            celsius: number("Temperature").map { Double($0) / 100 }
        )
    }
}

/// The calm wording for when to plug in. Wattage is left to the Energy Inspector.
nonisolated enum PlugInAdvisor {
    static let floor = 20.0

    struct Suggestion: Equatable {
        var title: String
        var detail: String?
    }

    /// When the battery will reach the floor, for the main card while on battery.
    static func suggestion(percent: Int, drain: DrainRate?, now: Date = .now) -> Suggestion {
        if Double(percent) <= floor {
            return Suggestion(title: "Plug in now", detail: "Battery is at \(percent)%")
        }
        guard let drain, drain.percentPerHour > 0 else {
            return Suggestion(title: "Estimating battery time…")
        }
        let hours = (Double(percent) - floor) / drain.percentPerHour
        guard hours <= 12 else {
            return Suggestion(title: "No need to plug in for a while")
        }
        let minutes = Int(hours * 60)
        let duration = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        let clock = now.addingTimeInterval(hours * 3600).formatted(date: .omitted, time: .shortened)
        return Suggestion(title: "Plug in around \(clock)", detail: "in ~\(duration)")
    }

    /// A heads-up only when the sprint would take the battery below the floor.
    static func sprintWarning(
        percent: Int?,
        isPluggedIn: Bool,
        drain: DrainRate?,
        sprintMinutes: Int,
        minutesLeft: Double
    ) -> String? {
        guard let percent, !isPluggedIn else { return nil }
        let projected = Double(percent) - (drain?.percentPerHour ?? 0) * minutesLeft / 60
        guard Double(percent) <= floor || projected < floor else { return nil }
        return "Plug in to finish this \(sprintMinutes)m sprint above 20%"
    }
}
#endif
