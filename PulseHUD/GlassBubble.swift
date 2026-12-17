import SwiftUI

extension View {
    /// Glass card with a gradient hairline border, soft shadow, ambient glow and hover lift.
    ///
    /// Cards with text fields pass `lifts: false` so they hold still while you type.
    func glassBubble(glow: Color, padding: CGFloat = 22, lifts: Bool = true) -> some View {
        modifier(GlassBubble(glow: glow, padding: padding, lifts: lifts))
    }

    /// Capsule background shared by header pills and buttons.
    func glassCapsule() -> some View {
        surface(in: Capsule(), border: 0.4)
            .contentShape(.capsule)
    }

    /// Springs the view into place, staggered by `order`.
    func appear(_ isShown: Bool, order: Int) -> some View {
        opacity(isShown ? 1 : 0)
            .scaleEffect(isShown ? 1 : 0.9)
            .offset(y: isShown ? 0 : 24)
            .animation(.spring(response: 0.55, dampingFraction: 0.75).delay(Double(order) * 0.08), value: isShown)
    }
}

private struct GlassBubble: ViewModifier {
    let glow: Color
    let padding: CGFloat
    let lifts: Bool
    @State private var isHovered = false
    @Environment(\.glass) private var glass

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                RadialGradient(
                    colors: [glow.opacity(0.3), .clear],
                    center: .topLeading, startRadius: 0, endRadius: 420
                )
            }
            .background(.primary.opacity(glass.fillOpacity))
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.6), .white.opacity(0.1)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .shadow(color: .black.opacity(glass.isSaving ? 0 : 0.2), radius: glass.isSaving ? 0 : 18, y: 10)
            .scaleEffect(isHovered && lifts && !glass.isSaving ? 1.01 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isHovered)
            .onHover { isHovered = $0 }
    }
}
