#if os(macOS)
import CoreBluetooth
import CoreLocation
import EventKit
import SwiftUI

/// What PulseHUD has been allowed to do, with links to change it. Checking never prompts.
struct PermissionsView: View {
    let controller: PanelController

    enum Status {
        case allowed, denied, notAsked, unknown

        var title: String {
            switch self {
            case .allowed: "Allowed"
            case .denied: "Off"
            case .notAsked: "Not asked yet"
            case .unknown: "Open the app to check"
            }
        }
    }

    @State private var automation: [MusicSource: Status] = [:]

    var body: some View {
        VStack(spacing: 8) {
            row("Location (weather)", location, pane: "Privacy_LocationServices")
            row("Reminders", reminders, pane: "Privacy_Reminders")
            row("Calendars (study slots)", calendars, pane: "Privacy_Calendars")
            row("Bluetooth", bluetooth, pane: "Privacy_Bluetooth")
            ForEach(MusicSource.allCases) { source in
                row("Control \(source.title)", automation[source] ?? .unknown, pane: "Privacy_Automation")
            }
            status("⌥ Space shortcut", controller.isHotKeyActive ? "Active" : "Unavailable", isGood: controller.isHotKeyActive)
            status("Firefox extension", controller.firefox.isConnected ? "Connected" : "Offline", isGood: controller.firefox.isConnected)
        }
        .font(.callout)
        .task {
            for source in MusicSource.allCases {
                automation[source] = await Self.automationStatus(bundleID: source.bundleID)
            }
        }
    }

    private var location: Status {
        switch CLLocationManager().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        default: .allowed
        }
    }

    private var reminders: Status {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    private var calendars: Status {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    private var bluetooth: Status {
        switch CBManager.authorization {
        case .allowedAlways: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    @concurrent private nonisolated static func automationStatus(bundleID: String) async -> Status {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return .unknown }
        switch AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, false) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unknown
        }
    }

    private func row(_ title: String, _ value: Status, pane: String) -> some View {
        HStack {
            status(title, value.title, isGood: value == .allowed)
            Button {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                    NSWorkspace.shared.open(url)
                    controller.hide(restoringFocus: false)
                }
            } label: {
                Image(systemName: "arrow.up.forward.square")
            }
            .buttonStyle(.plain)
            .help("Open System Settings")
            .accessibilityLabel("Open settings for \(title)")
        }
    }

    private func status(_ title: String, _ value: String, isGood: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(isGood ? .green : .orange).frame(width: 7, height: 7)
            Text(title)
            Spacer(minLength: 4)
            Text(value).foregroundStyle(.secondary)
        }
    }
}
#endif
