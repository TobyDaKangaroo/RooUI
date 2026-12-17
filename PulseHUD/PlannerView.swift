#if os(macOS)
import SwiftUI

enum PlannerTab: String, CaseIterable {
    case plan = "Planner", feedback = "Teacher Feedback"
}

/// Upcoming coursework with warnings, a time and place for each task, and Pamoja classes.
struct PlannerView: View {
    @Bindable var controller: PanelController

    var body: some View {
        VStack(spacing: 14) {
            header
            // Recomputed each minute, so slots never start in the past.
            if controller.plannerTab == .feedback {
                FeedbackList(controller: controller)
                    .padding(18)
                    .surface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            } else {
            TimelineView(.everyMinute) { context in
                HStack(alignment: .top, spacing: 16) {
                    PlannerList(controller: controller, now: context.date)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(18)
                        .surface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    if controller.extras.pamoja {
                        PamojaClassesView(controller: controller, now: context.date)
                            .frame(width: 340)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(18)
                            .surface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    }
                }
            }
            }
        }
        .task(id: controller.isVisible) {
            if controller.isVisible { await controller.scheduler.refresh() }
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            Label("Planner", systemImage: "calendar.badge.clock")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .fixedSize()
            Picker("Section", selection: $controller.plannerTab) {
                ForEach(PlannerTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            CountdownBadge(controller: controller)
            Spacer()
            // Only the plan has a horizon and warnings.
            if controller.plannerTab == .plan {
            HStack(spacing: 10) {
                Text("Weeks ahead: \(controller.weeksAhead)")
                    .monospacedDigit()
                    .fixedSize()
                Slider(
                    value: Binding(get: { Double(controller.weeksAhead) }, set: { controller.weeksAhead = Int($0.rounded()) }),
                    in: Double(Horizon.range.lowerBound)...Double(Horizon.range.upperBound),
                    step: 1
                ) { Text("Weeks ahead") }
                    .labelsHidden()
                    .frame(width: 160)
            }
            Picker("Warn me", selection: $controller.warningLeadHours) {
                ForEach(PreWarning.leadChoices, id: \.self) { Text("\($0)h ahead").tag($0) }
            }
            .fixedSize()
            }
            Button("Close", systemImage: "xmark.circle.fill") { controller.isPlannerOpen = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.title2)
                .help("Back to the HUD (Esc)")
        }
    }

}

extension PreWarning {
    /// "in 5h", or the date for a heavy day.
    func when(now: Date) -> String {
        if label == "Heavy day" {
            return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
        let hours = Int(date.timeIntervalSince(now) / 3600)
        return hours < 1 ? "within the hour" : hours < 48 ? "in \(hours)h" : "in \(hours / 24) days"
    }
}
#endif
