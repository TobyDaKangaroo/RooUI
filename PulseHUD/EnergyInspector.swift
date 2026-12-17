#if os(macOS)
import IOKit.ps
import SwiftUI

/// The plain-English view behind the battery card, with the technical figures folded away.
struct EnergyInspector: View {
    let controller: PanelController
    /// Closes the HUD after opening another app.
    let dismiss: () -> Void

    @AppStorage("batterySaver") private var saver = SaverMode.automatic
    @State private var showsDetails = false
    @Environment(\.glass) private var glass

    private var monitor: PowerMonitor { controller.power }

    var body: some View {
        @Bindable var controller = controller
        let status = monitor.status

        VStack(alignment: .leading, spacing: 12) {
            Label("Energy Inspector", systemImage: "bolt.batteryblock")
                .font(.headline)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(status.batteryPercent.map { "\($0)%" } ?? "AC power")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(status.isPluggedIn ? (status.isCharging ? "Charging" : "On wall power") : "On battery")
                    .foregroundStyle(.secondary)
                Spacer()
                if monitor.isLowPowerMode {
                    Pill("Low Power Mode", color: .yellow)
                }
            }
            Text(summary)
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Battery Saver visuals").font(.caption).foregroundStyle(.secondary)
                Picker("Battery Saver visuals", selection: $saver) {
                    ForEach(SaverMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Toggle("Pause background syncs on low battery", isOn: Binding(
                get: { controller.extras.pausesSyncWhenLow == true },
                set: { controller.extras.pausesSyncWhenLow = $0 }
            ))
            .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(tips, id: \.self) { tip in
                    Label(tip, systemImage: "leaf").font(.caption).foregroundStyle(.secondary)
                }
            }

            DisclosureGroup("Details", isExpanded: $showsDetails) {
                VStack(alignment: .leading, spacing: 10) {
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        row(powerTitle, powerValue)
                        row("5-minute average draw", averageValue)
                        if status.isPluggedIn {
                            row("Charger", status.chargerDescription)
                        }
                        row("Maximum capacity", monitor.reading?.healthPercent.map { "\($0)%" } ?? "—")
                        row("Condition", condition)
                        if let cycles = monitor.reading?.cycleCount {
                            row("Cycle count", "\(cycles)")
                        }
                        temperatureRow
                    }
                    Button("See what else uses power in Activity Monitor") {
                        NSWorkspace.shared.openApplication(
                            at: URL(filePath: "/System/Applications/Utilities/Activity Monitor.app"),
                            configuration: NSWorkspace.OpenConfiguration()
                        )
                        dismiss()
                    }
                    .controlSize(.small)
                }
                .font(.callout)
                .padding(.top, 6)
            }
        }
        .padding(18)
        .frame(width: 340)
        // macOS refreshes the values about once a minute; polling picks them up promptly.
        .task {
            while !Task.isCancelled {
                monitor.sampleDrain()
                try? await Task.sleep(for: .seconds(glass.isSaving ? 15 : 5))
            }
        }
    }

    private var summary: String {
        if controller.isSyncPaused { return "Battery is low — background syncs are paused" }
        if glass.isSaving { return monitor.status.isPluggedIn ? "Saving power — calmer visuals and slower checks" : "On battery — background polling slowed to save power" }
        return monitor.status.isPluggedIn ? "Plugged in — full live sync & smooth glass active" : "On battery — full effects are still on"
    }

    private var tips: [String] {
        var tips: [String] = []
        if !monitor.status.isPluggedIn {
            tips.append("Lowering screen brightness saves the most.")
            if !monitor.isLowPowerMode { tips.append("Low Power Mode is in System Settings > Battery.") }
        }
        tips.append("Hiding the HUD with Esc pauses its checks.")
        return tips
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }

    private var powerTitle: String {
        monitor.status.isPluggedIn ? "Charge rate" : "Current draw"
    }

    private var powerValue: String {
        guard let watts = monitor.reading?.watts else { return "—" }
        if monitor.status.isPluggedIn {
            return Self.watts(max(watts, 0))
        }
        // Just after unplugging the registry still shows the charging current.
        return watts < 0 ? Self.watts(-watts) : "Updating…"
    }

    private var averageValue: String {
        guard !monitor.status.isPluggedIn else { return "Measured on battery" }
        guard let drain = monitor.drain else { return "Updating…" }
        return (drain.isEstimate ? "about " : "") + Self.watts(drain.watts)
    }

    private var condition: String {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let problem = sources.lazy
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .compactMap { $0[kIOPSBatteryHealthConditionKey] as? String }
            .first { !$0.isEmpty }
        return problem ?? "Normal"
    }

    private var temperatureRow: some View {
        if let celsius = monitor.reading?.celsius {
            let status = celsius < 10 ? "Cold" : celsius < 35 ? "Normal" : celsius < 40 ? "Warm" : "Hot"
            let temperature = Measurement(value: celsius, unit: UnitTemperature.celsius)
                .formatted(.measurement(width: .abbreviated, usage: .general))
            return row("Battery temperature", "\(status) · \(temperature)")
        }
        // This Mac reports no battery temperature, so show how warm the system is running.
        let state = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
        return row("Mac thermal state", state)
    }

    private static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }
}
#endif
