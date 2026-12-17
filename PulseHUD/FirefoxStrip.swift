#if os(macOS)
import SwiftUI

/// Study Mode's one-line view of Firefox: status, sleeping tabs and the two actions.
struct FirefoxStrip: View {
    let controller: PanelController

    @State private var showsGuide = false

    var body: some View {
        let bridge = controller.firefox

        HStack(spacing: 10) {
            Button {
                showsGuide.toggle()
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(bridge.isConnected ? .green : .orange).frame(width: 7, height: 7)
                    Text("Firefox · \(bridge.isConnected ? "Connected" : "Offline")")
                        .font(.callout.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassCapsule()
            }
            .buttonStyle(.plain)
            .help("Setup guide")
            .popover(isPresented: $showsGuide) {
                FirefoxSetupGuide()
            }

            if let message = bridge.message {
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else if let snapshot = bridge.snapshot {
                Text("\(snapshot.sleeping) of \(snapshot.total) tabs sleeping")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .help(snapshot.containers.map { "\($0.name): \($0.tabs)" }.joined(separator: "\n"))
            }

            Spacer(minLength: 0)

            Button("Suspend Idle Tabs", systemImage: "moon.zzz") { bridge.send(.suspend) }
                .disabled(!bridge.isConnected)
            Button("Group Containers", systemImage: "rectangle.3.group") { bridge.send(.group) }
                .disabled(!bridge.isConnected)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .surface(in: Capsule())
        .onChange(of: controller.isVisible) { _, isVisible in
            if !isVisible { showsGuide = false }
        }
    }
}

private struct FirefoxSetupGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connect Firefox").font(.headline)
            Text("1. In Firefox, open about:debugging#/runtime/this-firefox")
            Text("2. Click “Load Temporary Add-on…”")
            Text("3. Choose manifest.json in the firefox-extension folder inside your PulseHUD project.")
            Text("Firefox removes temporary add-ons when it quits, so repeat this after a restart.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Copy Debugging Address") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("about:debugging#/runtime/this-firefox", forType: .string)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}
#endif
