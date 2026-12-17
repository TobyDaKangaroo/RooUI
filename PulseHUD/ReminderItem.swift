#if os(macOS)
import Foundation

/// A value copy of an incomplete reminder, with its urgency ranking.
nonisolated struct ReminderItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let list: String
    let due: Date?
    /// False for all-day reminders, which stay current until the day ends.
    let dueHasTime: Bool
    /// EventKit priority: 0 is none, 1...4 is high.
    let priority: Int

    struct Urgency: Equatable {
        var isOverdue = false
        var isDueSoon = false
        /// A ManageBac exam or core task coming up.
        var isMajor = false
        var isHighPriority = false
        var hasKeyword = false

        /// Each signal outweighs all the ones below it combined.
        var score: Int {
            (isOverdue ? 16 : 0) + (isDueSoon ? 8 : 0) + (isMajor ? 4 : 0)
                + (isHighPriority ? 2 : 0) + (hasKeyword ? 1 : 0)
        }
    }

    /// Low priority, or no date to act on.
    var isTuckable: Bool {
        // Anything due within a day stays in sight.
        if let due { return (6...9).contains(priority) && due > .now.addingTimeInterval(24 * 60 * 60) }
        return !(1...4).contains(priority)
    }

    func urgency(now: Date, calendar: Calendar = .current) -> Urgency {
        var urgency = Urgency()
        if let due {
            let deadline = dueHasTime
                ? due
                : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due)) ?? due
            urgency.isOverdue = deadline < now
            urgency.isDueSoon = !urgency.isOverdue && due <= now.addingTimeInterval(24 * 60 * 60)
        }
        urgency.isHighPriority = (1...4).contains(priority)
        // Whole words only, so "call" does not match "calligraphy".
        urgency.hasKeyword = title.lowercased()
            .firstMatch(of: /\b(exam|submit|deadline|urgent|pay|call)s?\b/) != nil
        return urgency
    }
}
#endif
