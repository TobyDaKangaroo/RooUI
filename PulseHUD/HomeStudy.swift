#if os(macOS)
import SwiftUI

/// The Home column for studying: what is next, how the week is going, the vault, and the big dates.
struct HomeStudyColumn: View {
    let controller: PanelController
    let hasAppeared: Bool

    var body: some View {
        let tasks = controller.tasks

        VStack(spacing: 14) {
            UpNextCard(controller: controller)
                .glassBubble(glow: .indigo, padding: 16)
                .appear(hasAppeared, order: 1)
            if !tasks.rings.isEmpty {
                RingsCard(rings: Array(tasks.rings.prefix(6)))
                    .glassBubble(glow: .purple, padding: 16)
                    .appear(hasAppeared, order: 2)
            }
            VaultQuickResume(controller: controller)
                .glassBubble(glow: .teal, padding: 16)
                .appear(hasAppeared, order: 3)
            if !tasks.countdowns.isEmpty {
                CountdownsCard(countdowns: tasks.countdowns)
                    .glassBubble(glow: .pink, padding: 16)
                    .appear(hasAppeared, order: 4)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct UpNextCard: View {
    let controller: PanelController

    var body: some View {
        let next = controller.tasks.deadlines.first

        VStack(alignment: .leading, spacing: 8) {
            Label("Up Next", systemImage: "bolt.fill").font(.headline)
            if let next {
                Text(next.title).font(.title3.weight(.semibold)).lineLimit(2)
                if let due = next.due, due < .distantFuture {
                    Text("Due \(due.formatted(.relative(presentation: .named)))").font(.callout).foregroundStyle(.secondary)
                }
                Button("Start \(controller.pomodoro.preset.title) Sprint", systemImage: "play.fill") {
                    // The sprint is for this task when it can be picked.
                    if let target = controller.tasks.targets.first(where: { $0.entry.id == next.id }) {
                        controller.focusTargetID = target.id
                    }
                    controller.isStudyMode = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                Text("Nothing is due. A good moment to review.").foregroundStyle(.secondary)
                Button("Open Study Mode", systemImage: "graduationcap") { controller.isStudyMode = true }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RingsCard: View {
    let rings: [SubjectRing]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("This Week", systemImage: "chart.pie").font(.headline)
            HStack(spacing: 10) {
                ForEach(rings) { ring in
                    VStack(spacing: 3) {
                        ZStack {
                            Circle().stroke(.primary.opacity(0.12), lineWidth: 6)
                            Circle().trim(from: 0, to: ring.fraction)
                                .stroke(color(ring), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(ring.done)/\(ring.total)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        }
                        .frame(width: 42, height: 42)
                        Text(ring.label).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(ring.label), \(ring.done) of \(ring.total) done")
                }
            }
            HStack(spacing: 10) {
                key("HL", .purple); key("SL", .teal); key("Pamoja", .orange)
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    private func color(_ ring: SubjectRing) -> Color {
        if ring.isPamoja { return .orange }
        return ring.level == "HL" ? .purple : .teal
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 7, height: 7); Text(text) }
    }
}

private struct CountdownsCard: View {
    let countdowns: [Countdown]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Coursework Countdowns", systemImage: "hourglass").font(.headline)
            ForEach(countdowns, id: \.title) { item in
                let days = item.days(from: .now)
                HStack {
                    Pill(item.kindLabel, color: .pink)
                    Text(item.title).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(days == 0 ? "today" : days == 1 ? "tomorrow" : "\(days) days").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout)
            }
        }
    }
}
#endif
