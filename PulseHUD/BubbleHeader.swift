#if os(macOS)
import SwiftUI

struct BubbleHeader: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .foregroundStyle(.secondary)
    }
}

/// Round translucent button used for transport and timer controls.
struct GlassCircleButton: View {
    let label: String
    let symbol: String
    var size: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .frame(width: size, height: size)
                .background(.primary.opacity(0.1), in: .circle)
                .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
#endif
