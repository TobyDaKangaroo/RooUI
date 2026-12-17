#if os(macOS)
import SwiftUI

/// Everything upcoming, grouped by how soon it is.
struct PlannerList: View {
    let controller: PanelController
    let now: Date

    private enum Filter: String, CaseIterable {
        case all = "All", managebac = "ManageBac", pamoja = "Pamoja", reminders = "Reminders", core = "IB Core"

        func includes(_ entry: Deadline) -> Bool {
            switch (self, entry) {
            case (.all, _), (.reminders, .reminder), (.core, .milestone): true
            case (.core, .course(let event)): CoreKind.of(event.title) != nil
            case (.managebac, .course(let event)): event.source == .managebac
            case (.pamoja, .course(let event)): event.source == .pamoja
            default: false
            }
        }
    }

    private struct Group: Identifiable {
        let title: String
        let entries: [Deadline]
        var id: String { title }
    }

    @State private var filter = Filter.all
    @State private var collapsed: Set<String> = ["Tucked Away"]
    @State private var selected: String?

    var body: some View {
        let scheduler = controller.scheduler
        let warnings = PreWarning.headlines(controller.tasks.warnings)
        let entries = entries
        let suggestions = controller.tasks.suggestions
        let filters = Filter.allCases.filter {
            ($0 != .core || controller.extras.tracksCore) && ($0 != .pamoja || controller.extras.pamoja)
        }

        VStack(alignment: .leading, spacing: 10) {
            ForEach(warnings) { warning in
                Label("\(warning.label): \(warning.text) · \(warning.when(now: now))", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.orange.opacity(0.22), in: .capsule)
            }

            HStack(spacing: 6) {
                ForEach(filters, id: \.self) { item in
                    Button(item.rawValue) { filter = item }
                        .buttonStyle(.plain)
                        .font(.callout.weight(filter == item ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(filter == item ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule)
                        .contentShape(.capsule)
                        .accessibilityAddTraits(filter == item ? .isSelected : [])
                }
            }

            if !controller.tasks.load.isEmpty, controller.extras.levels {
                Text("Heaviest: " + controller.tasks.load.joined(separator: "   "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if scheduler.access == .denied {
                note("Allow Calendars in System Settings > Privacy & Security to get suggested times.")
            }
            if let message = scheduler.message {
                note(message)
            }
            if controller.extras.pamoja, let message = controller.canvas.message {
                note(message)
            }
            ForEach(controller.feeds.filter { $0.isConnected && $0.message != nil && ($0.source == .managebac || controller.extras.pamoja) }, id: \.source) { feed in
                note("\(feed.source.title) could not sync, so work may be missing.")
            }

            let groups = groups(entries)
            if groups.isEmpty {
                VStack(spacing: 10) {
                    Text(controller.feeds.contains(where: \.isConnected) || controller.canvas.isConfigured
                        ? "Nothing here. Slide further ahead to get a head start."
                        : controller.extras.pamoja ? "Connect ManageBac or Pamoja to plan your coursework." : "Connect ManageBac to plan your coursework.")
                        .foregroundStyle(.secondary)
                    Button("Setup / Sources") { controller.isSetupOpen = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(groups) { group in
                            header(group)
                            if !collapsed.contains(group.title) {
                                ForEach(group.entries) { entry in
                                    PlanRow(
                                        controller: controller,
                                        entry: entry,
                                        suggestion: suggestions[entry.id],
                                        now: now,
                                        selected: $selected
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var entries: [Deadline] {
        let limit = now.addingTimeInterval(Double(controller.weeksAhead) * 7 * 24 * 60 * 60)
        let reminders = controller.shownReminders.filter { ($0.due ?? now) <= limit }
        let milestones = controller.extras.tracksCore
            ? controller.extras.milestones.filter { !$0.isDone && $0.due <= limit }
            : []
        return (Horizon.filter(controller.coursework, weeks: controller.weeksAhead, now: now).map(Deadline.course)
            + reminders.map(Deadline.reminder) + milestones.map(Deadline.milestone))
            .filter(filter.includes)
    }

    private func groups(_ entries: [Deadline]) -> [Group] {
        let preferences = controller.preferences
        let separate = !preferences.remindersInline && filter == .all
        let isReminder = { (entry: Deadline) in if case .reminder = entry { true } else { false } }
        let timed = preferences.order.sorted(separate ? entries.filter { !isReminder($0) } : entries, now: now)

        let soon = now.addingTimeInterval(48 * 60 * 60)
        let week = now.addingTimeInterval(7 * 24 * 60 * 60)
        func due(_ entry: Deadline) -> Date { entry.due ?? .distantFuture }

        var groups = [
            Group(title: "Today / Next 48h", entries: timed.filter { due($0) <= soon }),
            Group(title: "This Week", entries: timed.filter { due($0) > soon && due($0) <= week }),
            Group(title: "Upcoming Weeks", entries: timed.filter { due($0) > week && $0.due != nil }),
            Group(title: "No Date", entries: timed.filter { $0.due == nil }),
        ]
        if separate {
            groups.append(Group(title: "Reminders", entries: preferences.order.sorted(entries.filter(isReminder), now: now)))
        }
        groups.append(Group(title: "Tucked Away", entries: controller.tuckedReminders.map(Deadline.reminder).filter(filter.includes)))
        return groups.filter { !$0.entries.isEmpty }
    }

    private func header(_ group: Group) -> some View {
        let isCollapsed = collapsed.contains(group.title)

        return Button {
            if isCollapsed { collapsed.remove(group.title) } else { collapsed.insert(group.title) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").frame(width: 12)
                Text(group.title)
                Text("\(group.entries.count)").foregroundStyle(.secondary)
                Spacer()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.top, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }
}

/// One task on one line. Its actions appear on hover or selection, and always in the menu.
private struct PlanRow: View {
    let controller: PanelController
    let entry: Deadline
    let suggestion: DateInterval?
    let now: Date
    @Binding var selected: String?

    @Environment(\.openURL) private var openURL
    @State private var isHovered = false
    @State private var isNamingSpot = false
    @State private var customSpot = ""

    private var event: CourseEvent? {
        if case .course(let event) = entry { event } else { nil }
    }

    private var spot: String {
        event.map { controller.spot(for: $0) } ?? controller.preferences.deskSpot
    }

    var body: some View {
        let slot = controller.scheduler.accepted[entry.id]
        let isActive = isHovered || selected == entry.id

        HStack(spacing: 8) {
            Button(action: complete) {
                Image(systemName: "circle")
                    .foregroundStyle(isOverdue ? Color.red : .secondary)
            }
            .buttonStyle(.plain)
            .help("Mark as done")
            .accessibilityLabel("Complete \(entry.title)")

            Text(entry.title).font(.callout).lineLimit(1).help(entry.title)
            pill
            Spacer(minLength: 4)

            if isActive {
                if slot == nil, let suggestion {
                    Button("Accept Slot") { accept(suggestion) }
                }
                Button("Start Sprint") { controller.startSprint(on: entry) }
                Button("Practice Exam", systemImage: "doc.richtext") {
                    var subject = ""
                    if case .course(let event) = entry { subject = event.course ?? event.subject ?? "" }
                    controller.assistant.openGenerator(subject: subject, topic: entry.title)
                }
                .help("Generate an HTML practice exam for this task")
            } else if let slot {
                Label(time(slot.interval), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else if let suggestion {
                Text(time(suggestion)).foregroundStyle(.secondary)
            }
            Text(dueText)
                .foregroundStyle(isOverdue ? Color.red : .secondary)
                .frame(minWidth: 74, alignment: .trailing)
            menu(slot: slot)
        }
        .font(.caption)
        .controlSize(.small)
        .lineLimit(1)
        .monospacedDigit()
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(.primary.opacity(isActive ? 0.12 : 0.04), in: .rect(cornerRadius: 8, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { selected = selected == entry.id ? nil : entry.id }
        .onHover { isHovered = $0 }
        .popover(isPresented: $isNamingSpot) {
            TextField("Where?", text: $customSpot)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .padding(12)
                .onSubmit {
                    if let event { controller.setSpot(customSpot, for: event) }
                    isNamingSpot = false
                }
        }
    }

    @ViewBuilder private var pill: some View {
        let style: (text: String, color: Color) = switch entry {
        case .reminder(let item): (item.list, .gray)
        case .course(let event): (event.subject ?? event.course ?? event.source.title, event.source == .pamoja ? .teal : .indigo)
        case .milestone(let milestone): (milestone.kind.rawValue, .pink)
        }
        Text(style.text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(style.color.opacity(0.35), in: .capsule)
            .fixedSize()
        if controller.extras.levels, let level = CourseLabel.level(event?.course) {
            Pill(level, color: level == "HL" ? .orange : .gray)
        }
        if controller.extras.tracksCore, !controller.extras.isCompact, let core = event.flatMap({ CoreKind.of($0.title) }) {
            Pill(core.rawValue, color: .pink)
        }
    }

    private func menu(slot: StudyScheduler.Slot?) -> some View {
        Menu {
            Section("Where: \(spot)") {
                if let suggestion, slot == nil {
                    Button("Accept \(time(suggestion))") { accept(suggestion) }
                }
                if slot != nil {
                    Button("Remove Study Slot") { controller.scheduler.remove(entry.id) }
                }
                Button("Start Sprint") { controller.startSprint(on: entry) }
                if let event, let url = event.url, url.scheme == "https" {
                    if event.source == .pamoja {
                        PamojaOpenButtons(controller: controller, title: event.title, url: url, hasSubmission: event.kind == .deadline)
                    } else {
                        Button("Open") { openURL(url) }
                    }
                }
            }
            if let event {
                Menu("Change Where") {
                    let preferences = controller.preferences
                    ForEach([preferences.deskSpot, preferences.onlineSpot, preferences.lightSpot, "Library"], id: \.self) { choice in
                        Button(choice) { controller.setSpot(choice, for: event) }
                    }
                    Button("Custom…") {
                        customSpot = spot
                        isNamingSpot = true
                    }
                    Button("Use Suggestion") { controller.setSpot(nil, for: event) }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Actions for \(entry.title)")
    }

    private var isOverdue: Bool { entry.urgency(now: now).isOverdue }

    private var dueText: String {
        guard let due = entry.due else { return "No date" }
        if Calendar.current.isDate(due, inSameDayAs: now) { return "Today" }
        let day = due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return event?.kind == .lesson ? "by \(day)" : day
    }

    private func time(_ slot: DateInterval) -> String {
        "\(slot.start.formatted(.dateTime.weekday(.abbreviated))) \(slot.start.formatted(date: .omitted, time: .shortened))"
    }

    private func accept(_ slot: DateInterval) {
        controller.scheduler.accept(slot, for: entry.id, title: entry.title, location: spot)
    }

    private func complete() {
        controller.complete(entry)
    }
}
#endif
