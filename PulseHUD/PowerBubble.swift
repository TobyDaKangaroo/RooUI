#if os(macOS)
import SwiftUI

/// The calm battery card. Clicking it opens the Energy Inspector.
struct EnergyCard: View {
    let controller: PanelController

    @State private var isHovered = false
    @State private var showsInspector = false

    var body: some View {
        PowerBubble(monitor: controller.power)
            .glassBubble(glow: .green)
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.white.opacity(isHovered ? 0.06 : 0))
                    .allowsHitTesting(false)
            }
            .contentShape(.rect(cornerRadius: 28, style: .continuous))
            .onHover { isHovered = $0 }
            .onTapGesture { showsInspector.toggle() }
            .popover(isPresented: $showsInspector, arrowEdge: .bottom) {
                EnergyInspector(controller: controller) {
                    showsInspector = false
                    controller.hide(restoringFocus: false)
                }
            }
            .onChange(of: controller.isVisible) { _, isVisible in
                if !isVisible { showsInspector = false }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows energy details")
            .accessibilityAction { showsInspector.toggle() }
    }
}

/// Percentage ring with a plug-in suggestion, or charger speed and time to full.
struct PowerBubble: View {
    let monitor: PowerMonitor

    var body: some View {
        let status = monitor.status
        let fraction = Double(status.batteryPercent ?? 0) / 100

        HStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(.primary.opacity(0.12), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(ringColor(status), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    if status.isPluggedIn {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(ringColor(status))
                    }
                    Text(status.batteryPercent.map { "\($0)%" } ?? "AC")
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .frame(width: 88, height: 88)
            .animation(.spring, value: fraction)
            .accessibilityElement()
            .accessibilityLabel("Battery")
            .accessibilityValue(status.batteryPercent.map { "\($0) percent" } ?? "None")

            VStack(alignment: .leading, spacing: 6) {
                if status.isPluggedIn {
                    // One badge, one line of detail. Neither wraps; the detail shrinks a little before it would.
                    Text(status.speedBadge)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(ringColor(status).opacity(0.25), in: .capsule)
                    Text(pluggedInLine(status))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else if let percent = status.batteryPercent {
                    // Refreshed each minute so the countdown stays current.
                    TimelineView(.everyMinute) { _ in
                        let suggestion = PlugInAdvisor.suggestion(percent: percent, drain: monitor.drain)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(suggestion.title)
                                .font(.title3.weight(.medium))
                                .lineLimit(2)
                            if let detail = suggestion.detail {
                                Text(detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
    }

    private func pluggedInLine(_ status: PowerStatus) -> String {
        // Held charge near full reads better as a health note than as "Not charging".
        if let percent = status.batteryPercent, percent >= 80, !status.isCharging {
            return "Charged & running on wall power"
        }
        return status.timeDescription
    }

    private func ringColor(_ status: PowerStatus) -> Color {
        if status.isPluggedIn { return .green }
        return (status.batteryPercent ?? 100) <= 20 ? .red : .blue
    }
}
#endif
