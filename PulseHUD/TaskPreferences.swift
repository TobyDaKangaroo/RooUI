#if os(macOS)
import Foundation

/// Which tasks come first in lists.
nonisolated enum TaskOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case overdueFirst, todayFirst, soonest

    var id: Self { self }
    var title: String {
        switch self {
        case .overdueFirst: "Overdue first"
        case .todayFirst: "Due today first"
        case .soonest: "Due soonest"
        }
    }

    func sorted(_ items: [Deadline], now: Date, calendar: Calendar = .current) -> [Deadline] {
        let byDate = items.sorted {
            let a = $0.due ?? .distantFuture, b = $1.due ?? .distantFuture
            return a != b ? a < b : $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        switch self {
        case .soonest:
            return byDate
        case .overdueFirst:
            return Deadline.ranked(items, now: now, calendar: calendar)
        case .todayFirst:
            func isToday(_ item: Deadline) -> Bool { item.due.map { calendar.isDate($0, inSameDayAs: now) } ?? false }
            return byDate.filter(isToday) + byDate.filter { !isToday($0) }
        }
    }
}

/// How the student likes tasks and reminders to behave.
nonisolated struct TaskPreferences: Codable, Equatable, Sendable {
    static let key = "task_preferences"
    static let heavyRange = 1...12
    static let blockChoices = [25, 45, 60]

    /// This many tasks on one day counts as a heavy day.
    var heavyDay = 4
    var order = TaskOrder.overdueFirst
    /// Reminders among the school deadlines, or in a section of their own.
    var remindersInline = true
    var blockMinutes = 45
    /// Leaves room between study slots, and fewer of them on heavy days.
    var spreadsHeavyDays = true
    var deskSpot = StudySpot.desk
    var onlineSpot = StudySpot.portal
    var lightSpot = StudySpot.light
    var hidesCompleted = true
    /// Keeps low-priority and undated reminders out of sight until asked for.
    var tucksLowPriority = false
    /// Pamoja courses the student switched off.
    var hiddenCourses: Set<String> = []

    /// Study slots offered on one day.
    var slotsPerDay: Int {
        max(1, min(4, spreadsHeavyDays ? heavyDay / 2 : heavyDay))
    }

    var breakMinutes: Int { spreadsHeavyDays ? 45 : 15 }

    static func load(from defaults: UserDefaults = .standard) -> TaskPreferences {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(TaskPreferences.self, from: data) else { return TaskPreferences() }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// The first-run welcome is shown once, unless asked for again.
nonisolated enum FirstLaunch {
    static let key = "hasCompletedFirstLaunchSetup"

    static func isNeeded(_ defaults: UserDefaults = .standard) -> Bool {
        // Anyone who finished the earlier setup screen has already had their first launch.
        if defaults.object(forKey: key) == nil, defaults.bool(forKey: "hasCompletedSetup") {
            defaults.set(true, forKey: key)
        }
        return !defaults.bool(forKey: key)
    }
}
#endif
