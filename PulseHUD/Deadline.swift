#if os(macOS)
import Foundation

/// An entry in the urgency-ranked list: an Apple reminder or a ManageBac or Pamoja deadline.
nonisolated enum Deadline: Identifiable, Equatable, Sendable {
    case reminder(ReminderItem)
    case course(CourseEvent)
    case milestone(Milestone)

    var id: String {
        switch self {
        case .reminder(let item): "reminder-\(item.id)"
        case .course(let event): event.planID
        case .milestone(let milestone): "milestone-\(milestone.id)"
        }
    }

    var title: String {
        switch self {
        case .reminder(let item): item.title
        case .course(let event): event.title
        case .milestone(let milestone): milestone.title
        }
    }

    var due: Date? {
        switch self {
        case .reminder(let item): item.due
        case .course(let event): event.due
        case .milestone(let milestone): milestone.due
        }
    }

    func urgency(now: Date, calendar: Calendar = .current) -> ReminderItem.Urgency {
        switch self {
        case .reminder(let item):
            return item.urgency(now: now, calendar: calendar)
        case .milestone(let milestone):
            var urgency = ReminderItem.Urgency()
            urgency.isOverdue = milestone.due < now
            urgency.isDueSoon = !urgency.isOverdue && milestone.due <= now.addingTimeInterval(48 * 60 * 60)
            urgency.isMajor = milestone.due <= now.addingTimeInterval(14 * 24 * 60 * 60)
            return urgency
        case .course(let event):
            var urgency = ReminderItem.Urgency()
            let deadline = event.deadline(calendar: calendar)
            urgency.isOverdue = deadline < now
            urgency.isDueSoon = !urgency.isOverdue && event.due <= now.addingTimeInterval(48 * 60 * 60)
            // An exam two months away should not crowd out this week's work.
            urgency.isMajor = event.isMajor && event.due <= now.addingTimeInterval(14 * 24 * 60 * 60)
            return urgency
        }
    }

    static func ranked(_ items: [Deadline], now: Date, calendar: Calendar = .current) -> [Deadline] {
        items.sorted { a, b in
            let scoreA = a.urgency(now: now, calendar: calendar).score
            let scoreB = b.urgency(now: now, calendar: calendar).score
            if scoreA != scoreB { return scoreA > scoreB }
            let dueA = a.due ?? .distantFuture, dueB = b.due ?? .distantFuture
            if dueA != dueB { return dueA < dueB }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
}

extension CourseEvent {
    /// Unique across both feeds, which may reuse UIDs.
    nonisolated var planID: String { "\(source.rawValue)-\(id)" }
}

/// The three reminders a big deadline breaks into.
nonisolated enum SubTasks {
    static let steps = ["Research & Outline", "First Draft", "Review & Submit"]

    /// Titles with due days spread evenly from now to the deadline.
    static func plan(for title: String, due: Date, now: Date) -> [(title: String, due: Date)] {
        let span = max(0, due.timeIntervalSince(now))
        return steps.enumerated().map { index, step in
            ("\(step): \(title)", now.addingTimeInterval(span * Double(index + 1) / Double(steps.count)))
        }
    }
}
#endif
