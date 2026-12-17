#if os(macOS)
import SwiftUI

/// Permission buttons for the setup wizard. Nothing is requested until its button is pressed,
/// so macOS asks one question at a time.
struct SetupPermissions: View {
    let controller: PanelController

    private struct Item: Identifiable {
        let id: String
        let title: String
        let detail: String
    }

    private let items = [
        Item(id: "reminders", title: "Apple Reminders", detail: "Lists, adds and ticks off your tasks."),
        Item(id: "com.spotify.client", title: "Spotify", detail: "Starts your study playlist. Open Spotify first."),
        Item(id: "com.apple.Music", title: "Apple Music", detail: "Starts your study playlist. Open Music first."),
        Item(id: "com.apple.Terminal", title: "Terminal", detail: "Only for the optional AI bridge and the Ollama install."),
    ]

    @State private var outcome: [String: String] = [:]
    @State private var asking: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.callout.weight(.semibold))
                        Text(outcome[item.id] ?? item.detail).font(.caption).foregroundStyle(outcome[item.id] == nil ? .secondary : .primary)
                    }
                    Spacer()
                    if asking == item.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(outcome[item.id] == "Allowed" ? "Allowed" : "Allow") { ask(item) }
                            .disabled(outcome[item.id] == "Allowed")
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    private func ask(_ item: Item) {
        asking = item.id
        Task {
            if item.id == "reminders" {
                outcome[item.id] = await controller.reminders.requestAccess() ? "Allowed" : "Not allowed. Change it in System Settings > Privacy & Security."
            } else {
                outcome[item.id] = await Self.askAutomation(bundleID: item.id, name: item.title)
            }
            asking = nil
        }
    }

    /// Asks macOS to prompt for permission to control one app. The app has to be running to be asked.
    @concurrent private nonisolated static func askAutomation(bundleID: String, name: String) async -> String {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return "Could not check." }
        switch AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true) {
        case noErr: return "Allowed"
        case OSStatus(errAEEventNotPermitted): return "Not allowed. Change it in System Settings > Privacy & Security > Automation."
        case -600: return "\(name) is not open. Open it and press Allow again."
        default: return "Could not ask. Try again."
        }
    }
}
#endif
