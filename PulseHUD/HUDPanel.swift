#if os(macOS)
import SwiftUI

/// Borderless overlay that covers a whole screen, above all app windows.
final class HUDPanel: NSPanel {
    /// Called when the user presses Esc while the HUD has keyboard focus.
    var onDismiss: () -> Void = {}
    /// Return true when the key was used.
    var onSpace: () -> Bool = { false }
    var onCommandP: () -> Bool = { false }

    init(rootView: some View) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        // Available on every Space, including over full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false

        // The window dictates the size. Letting the hosting view resize the window
        // through Auto Layout recursed until the stack overflowed.
        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.sizingOptions = []
        contentView = hosting
    }

    // Borderless windows refuse keyboard focus by default, which would break Esc.
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onDismiss()
    }

    // Reaches the window only if nothing with keyboard focus, such as a text field, took it.
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.charactersIgnoringModifiers == " ", modifiers.isEmpty {
            // Holding the key must not flicker between play and pause.
            if event.isARepeat || onSpace() { return }
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "p", onCommandP() {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Lets buttons respond to the first click while another app is active.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
#endif
