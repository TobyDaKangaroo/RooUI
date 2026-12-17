#if os(macOS)
import Foundation
import IOKit.ps

/// A snapshot of battery and charger state, parsed from IOKit dictionaries.
struct PowerStatus: Equatable {
    /// `nil` on Macs without a battery.
    var batteryPercent: Int?
    var isPluggedIn: Bool
    var isCharging: Bool
    var isCharged: Bool
    var minutesToFull: Int?
    var minutesToEmpty: Int?
    /// The charger's rated output, not the power being drawn right now.
    var adapterWatts: Int?

    init(battery: [String: Any]?, adapter: [String: Any]?) {
        if let battery,
           let current = battery[kIOPSCurrentCapacityKey] as? Int,
           let maximum = battery[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
            batteryPercent = Int((Double(current) / Double(maximum) * 100).rounded())
        }
        isPluggedIn = battery.map { $0[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue } ?? true
        isCharging = battery?[kIOPSIsChargingKey] as? Bool ?? false
        isCharged = battery?[kIOPSIsChargedKey] as? Bool ?? false
        // IOKit reports -1 while estimating and 0 when the value does not apply.
        minutesToFull = (battery?[kIOPSTimeToFullChargeKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        minutesToEmpty = (battery?[kIOPSTimeToEmptyKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        adapterWatts = isPluggedIn ? adapter?[kIOPSPowerAdapterWattsKey] as? Int : nil
    }

    static func current() -> PowerStatus {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = sources.lazy
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
        return PowerStatus(battery: battery, adapter: adapter)
    }

    var speedBadge: String {
        guard isPluggedIn else { return "On Battery" }
        return switch adapterWatts {
        case nil: "Plugged In"
        case .some(60...): "Fast Charging"
        case .some(20..<60): "Standard Charging"
        default: "Low Power / Trickle"
        }
    }

    var chargerDescription: String {
        guard isPluggedIn else { return "No charger connected" }
        guard let adapterWatts else { return "Power adapter" }
        return "\(adapterWatts)W USB-C / MagSafe"
    }

    var timeDescription: String {
        guard batteryPercent != nil else { return "This Mac has no battery" }
        if isPluggedIn {
            if isCharged { return "Fully charged" }
            // Plugged in but idle, e.g. Optimized Battery Charging or a weak charger.
            guard isCharging else { return "Not charging" }
            guard let minutesToFull else { return "Calculating time to full…" }
            return "\(Self.format(minutes: minutesToFull)) until 100%"
        }
        guard let minutesToEmpty else { return "Calculating time remaining…" }
        return "\(Self.format(minutes: minutesToEmpty)) remaining"
    }

    private static func format(minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let remainder = minutes % 60
        return remainder == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(remainder) min"
    }
}
#endif
