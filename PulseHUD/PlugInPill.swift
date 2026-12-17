#if os(macOS)
import SwiftUI

/// Study Mode's brief, amber heads-up.
struct PlugInPill: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "powerplug")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.orange.opacity(0.25), in: .capsule)
            .overlay(Capsule().strokeBorder(.orange.opacity(0.5), lineWidth: 1))
    }
}
#endif
