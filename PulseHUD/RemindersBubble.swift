#if os(macOS)
import SwiftUI

/// Apple Reminders, ManageBac and Pamoja deadlines in one urgency-ranked list.
struct RemindersBubble: View {
    let controller: PanelController
    var title = "Reminders"

    /// The last coursework item marked done, so a stray click is easy to undo.
    @State private var justCompleted: CourseEvent?

    private var manager: RemindersManager { controller.reminders }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                BubbleHeader(title: title, symbol: "checklist")
                Spacer()
                ReminderListsButton(controller: controller)
                Button {
                    controller.plannerTab = .plan
                    controller.openPlanner()
                } label: {
                    HStack(spacing: 5) {
                        if controller.feeds.contains(where: { $0.isConnected && $0.message != nil }) {
                            Circle().fill(.orange).frame(width: 7, height: 7)
                        }
                        Text("Planner").font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassCapsule()
                }
                .buttonStyle(.plain)
                .help("Plan coursework")
                Button("Teacher Feedback", systemImage: "text.bubble") {
                    controller.plannerTab = .feedback
                    controller.openPlanner()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .help("Teacher Feedback")
            }

            CountdownBadge(controller: controller)
            let entries = controller.deadlines
            let tucked = controller.tuckedReminders
            let done = controller.preferences.hidesCompleted ? [] : manager.completedToday
            if entries.isEmpty, tucked.isEmpty, done.isEmpty {
                placeholder(emptyText)
            } else {
                // Re-ranks each minute, so items turn overdue on time.
                TimelineView(.everyMinute) { context in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            list(entries, tucked: tucked, done: done, now: context.date)
                        }
                    }
                }
                if manager.access == .denied {
                    note("Reminders are hidden. Allow access in System Settings > Privacy & Security.")
                }
            }

            if let done = justCompleted, controller.feed(done.source).completedIDs.contains(done.id) {
                HStack {
                    Text("Done: \(done.title)").lineLimit(1)
                    Spacer()
                    Button("Undo") { controller.feed(done.source).setCompleted(done, false) }
                        .buttonStyle(.link)
                }
                .font(.caption)
            }
            if let warning = PreWarning.headlines(controller.tasks.warnings, limit: 1).first {
                note("\(warning.label): \(warning.text) \(warning.when(now: .now))")
            }
            ForEach(controller.feeds.filter { $0.isConnected && $0.message != nil && ($0.source == .managebac || controller.extras.pamoja) }, id: \.source) { feed in
                note("\(feed.source.title) could not sync, so deadlines may be missing.")
            }
            if controller.feeds.contains(where: \.isConnected) {
                Text("Coursework for the next \(controller.weeksAhead == 1 ? "week" : "\(controller.weeksAhead) weeks")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let message = manager.message {
                note(message)
            }
        }
    }

    @ViewBuilder private func list(_ entries: [Deadline], tucked: [ReminderItem], done: [ReminderItem], now: Date) -> some View {
        let preferences = controller.preferences
        // Already in the chosen order.
        let ordered = entries
        let isReminder = { (entry: Deadline) in if case .reminder = entry { true } else { false } }

        if preferences.remindersInline {
            ForEach(ordered) { row($0, now: now) }
        } else {
            ForEach(ordered.filter { !isReminder($0) }) { row($0, now: now) }
            if ordered.contains(where: isReminder) {
                heading("Reminders")
                ForEach(ordered.filter(isReminder)) { row($0, now: now) }
            }
        }
        if !tucked.isEmpty {
            DisclosureGroup("\(tucked.count) tucked away") {
                ForEach(tucked) { row(.reminder($0), now: now) }
            }
            .font(.caption)
        }
        if !done.isEmpty {
            heading("Done today")
            ForEach(done) { item in
                Label(item.title, systemImage: "checkmark.circle.fill")
                    .strikethrough()
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyText: String {
        switch manager.access {
        case .unknown: "Waiting for Reminders access…"
        case .denied: "Allow Reminders in System Settings > Privacy & Security."
        case .granted: manager.selectedListIDs.isEmpty ? "No personal lists ticked" : "All caught up"
        }
    }

    @ViewBuilder private func row(_ entry: Deadline, now: Date) -> some View {
        let urgency = entry.urgency(now: now)
        switch entry {
        case .milestone(let milestone):
            DeadlineRow(title: milestone.title, detail: detail(milestone.due, hasTime: false, milestone.kind.rawValue), urgency: urgency) {
                controller.complete(entry)
            }
        case .reminder(let item):
            DeadlineRow(title: item.title, detail: detail(item.due, hasTime: item.dueHasTime, item.list), urgency: urgency) {
                manager.complete(item)
            }
        case .course(let event):
            ManageBacRow(
                controller: controller,
                event: event,
                detail: detail(event.due, hasTime: event.hasTime, nil),
                urgency: urgency
            ) {
                controller.feed(event.source).setCompleted(event, true)
                justCompleted = event
            }
        }
    }

    private func detail(_ due: Date?, hasTime: Bool, _ list: String?) -> String {
        let date = due.map { $0.formatted(date: .abbreviated, time: hasTime ? .shortened : .omitted) }
        return [date, list].compactMap(\.self).joined(separator: " · ")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Chooses which personal lists feed the HUD.
private struct ReminderListsButton: View {
    let controller: PanelController

    @State private var showsLists = false

    var body: some View {
        let manager = controller.reminders

        Button {
            showsLists.toggle()
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.body)
                .foregroundStyle(.secondary)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Choose reminder lists")
        .accessibilityLabel("Choose reminder lists")
        .popover(isPresented: $showsLists, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your Reminder Lists").font(.headline)
                if manager.lists.isEmpty {
                    Text(manager.access == .granted ? "No personal lists found." : "Reminders access is needed first.")
                        .foregroundStyle(.secondary)
                }
                ForEach(manager.lists) { list in
                    Toggle(list.title, isOn: Binding(
                        get: { manager.selectedListIDs.contains(list.id) },
                        set: { manager.setList(list.id, isIncluded: $0) }
                    ))
                    .toggleStyle(.checkbox)
                }
                Text("Family and subscribed lists are always left out. macOS does not say which other lists are shared, so untick those here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 280, alignment: .leading)
        }
        .onChange(of: controller.isVisible) { _, isVisible in
            if !isVisible { showsLists = false }
        }
    }
}

/// A coursework deadline. Clicking it marks it done; hovering offers sub-tasks.
private struct ManageBacRow: View {
    let controller: PanelController
    let event: CourseEvent
    let detail: String
    let urgency: ReminderItem.Urgency
    let complete: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var isHovered = false
    @State private var isSplitting = false

    private var canSplit: Bool { !controller.feed(event.source).splitIDs.contains(event.id) }

    var body: some View {
        DeadlineRow(title: event.title, detail: detail, urgency: urgency, subject: event.subject, source: event.source, complete: complete) {
            if isHovered && canSplit {
                Button(action: split) {
                    Label("Break into Sub-Tasks", systemImage: "list.bullet.indent")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.tint.opacity(0.55), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(isSplitting)
            }
        }
        .contentShape(.rect(cornerRadius: 14, style: .continuous))
        .onTapGesture(perform: complete)
        .onHover { isHovered = $0 }
        .help("Click to mark as done")
        .contextMenu {
            Button("Break into Sub-Tasks", action: split)
                .disabled(!canSplit)
            Button("Set as Focus Target") { controller.focusTargetID = event.planID }
            if let url = event.url, url.scheme == "https" {
                if event.source == .pamoja {
                    PamojaOpenButtons(controller: controller, title: event.title, url: url, hasSubmission: event.kind == .deadline)
                } else {
                    Button("Open in \(event.source.title)") { openURL(url) }
                }
            }
            Button("Mark as Done", action: complete)
        }
        .accessibilityAction(named: "Break into Sub-Tasks", split)
    }

    private func split() {
        guard canSplit, !isSplitting else { return }
        isSplitting = true
        Task {
            let plan = SubTasks.plan(for: event.title, due: event.due, now: .now)
            if let ids = await controller.reminders.add(plan, notes: event.subject) {
                controller.feed(event.source).markSplit(event, reminders: ids)
            }
            isSplitting = false
        }
    }
}

private struct DeadlineRow<Accessory: View>: View {
    let title: String
    let detail: String
    let urgency: ReminderItem.Urgency
    var subject: String?
    var source: FeedSource?
    let complete: () -> Void
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: complete) {
                Image(systemName: "circle")
                    .font(.title3)
                    .foregroundStyle(badge?.color ?? .secondary)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Mark as completed")
            .accessibilityLabel("Complete \(title)")

            VStack(alignment: .leading, spacing: 4) {
                Text(title).lineLimit(2)
                // The date moves to its own line rather than being cut off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        tags
                        dateText.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) { tags }
                        dateText
                    }
                }
                accessory
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var tags: some View {
        if let source {
            Image(systemName: source.symbol)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .help(source.title)
                .accessibilityLabel(source.title)
        }
        if let subject {
            chip(subject, color: .indigo)
        }
        if let badge {
            chip(badge.title, color: badge.color)
        }
    }

    private var dateText: some View {
        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.35), in: .capsule)
    }

    /// The most urgent signal decides the badge.
    private var badge: (title: String, color: Color)? {
        if urgency.isOverdue { return ("Overdue", .red) }
        if urgency.isDueSoon { return ("Due soon", .orange) }
        if urgency.isMajor { return ("Major", .pink) }
        if urgency.isHighPriority { return ("High priority", .purple) }
        if urgency.hasKeyword { return ("Important", .yellow) }
        return nil
    }
}

extension DeadlineRow where Accessory == EmptyView {
    init(title: String, detail: String, urgency: ReminderItem.Urgency, complete: @escaping () -> Void) {
        self.init(title: title, detail: detail, urgency: urgency, complete: complete) { EmptyView() }
    }
}
#endif
