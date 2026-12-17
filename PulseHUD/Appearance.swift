#if os(macOS)
import SwiftUI

nonisolated enum GlassIntensity: String, CaseIterable, Identifiable, Sendable {
    case frosted, balanced, legible

    var id: Self { self }
    var title: String {
        switch self {
        case .frosted: "Frosted"
        case .balanced: "Balanced"
        case .legible: "Legible"
        }
    }
}

nonisolated enum AccentTint: String, CaseIterable, Identifiable, Sendable {
    case indigo, blue, teal, green, pink, orange, graphite

    var id: Self { self }
    var color: Color {
        switch self {
        case .indigo: .indigo
        case .blue: .blue
        case .teal: .teal
        case .green: .green
        case .pink: .pink
        case .orange: .orange
        case .graphite: .gray
        }
    }
}

/// When to trade visual richness for battery life.
nonisolated enum SaverMode: String, CaseIterable, Identifiable, Sendable {
    case automatic, on, off

    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .on: "Always"
        case .off: "Never"
        }
    }

    func isActive(onBattery: Bool, lowPower: Bool) -> Bool {
        switch self {
        case .automatic: onBattery || lowPower
        case .on: true
        case .off: false
        }
    }
}

/// How often things are polled.
nonisolated struct Pace: Equatable, Sendable {
    var isVisible: Bool
    var isSaving: Bool

    var music: Duration { .seconds(isSaving ? 12 : 5) }
    var bluetooth: Duration { .seconds(isSaving ? 30 : 10) }
    var battery: Duration { .seconds(!isVisible ? 60 : isSaving ? 30 : 10) }
    var feeds: Duration { .seconds(isSaving ? 40 * 60 : 20 * 60) }
    var weather: Duration { .seconds(isSaving ? 30 * 60 : 15 * 60) }
    /// The countdown only needs a finer tick while someone can see it.
    var timer: Duration { .milliseconds(!isVisible ? 1000 : isSaving ? 500 : 250) }
}

/// The look every surface draws itself with.
nonisolated struct GlassAppearance: Equatable, Sendable {
    var intensity = GlassIntensity.balanced
    var accent = AccentTint.indigo
    var isSaving = false
    var reduceTransparency = false

    /// The one live blur, behind the whole HUD. Nil draws a plain scrim instead.
    var backdrop: Material? {
        guard !isSaving, !reduceTransparency else { return nil }
        return switch intensity {
        case .frosted: .ultraThin
        case .balanced: .thin
        case .legible: nil
        }
    }

    var scrimOpacity: Double {
        reduceTransparency ? 1 : backdrop == nil ? 0.92 : 0
    }

    /// Cards are flat fills over the backdrop, so blurs never stack.
    var fillOpacity: Double {
        switch intensity {
        case .frosted: 0.04
        case .balanced: 0.07
        case .legible: 0.11
        }
    }
}

extension EnvironmentValues {
    @Entry var glass = GlassAppearance()
}

extension View {
    /// A card or pill background without a blur of its own.
    func surface(in shape: some InsettableShape, border: Double = 0.3) -> some View {
        modifier(Surface(shape: shape, border: border))
    }
}

private struct Surface<S: InsettableShape>: ViewModifier {
    let shape: S
    let border: Double
    @Environment(\.glass) private var glass

    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(glass.fillOpacity), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(border), lineWidth: 1))
    }
}

/// The full-screen layer behind everything.
struct Backdrop: View {
    @Environment(\.glass) private var glass

    var body: some View {
        if let material = glass.backdrop {
            Rectangle().fill(material)
        } else {
            Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(glass.scrimOpacity))
        }
    }
}
#endif
