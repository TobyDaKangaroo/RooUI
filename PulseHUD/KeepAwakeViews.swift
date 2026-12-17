#if os(macOS)
import SwiftUI

/// The setup card's switch for holding the display awake.
struct KeepAwakeToggle: View {
    @Bindable var controller: PanelController

    var body: some View {
        Toggle("Keep the display awake during focus sprints", isOn: $controller.keepsDisplayAwake)
            .toggleStyle(.checkbox)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

/// Shows while the display is being held awake. Clicking turns the feature off or on.
struct DisplayAwakeBadge: View {
    let controller: PanelController

    var body: some View {
        let isHeld = controller.displayAwake.isHeld
        let pomodoro = controller.pomodoro

        if isHeld || (pomodoro.isRunning && pomodoro.phase == .focus) {
            Button {
                controller.keepsDisplayAwake.toggle()
            } label: {
                Label(isHeld ? "Display stays awake" : "Display may sleep", systemImage: isHeld ? "cup.and.saucer.fill" : "moon.zzz")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHeld ? .primary : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .help(isHeld ? "Click to let the display sleep" : "Click to keep the display awake")
        }
    }
}
#endif
