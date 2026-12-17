#if os(macOS)
import Foundation

/// The coursework horizon chosen with the "Weeks Ahead" slider.
nonisolated enum Horizon {
    static let key = "weeksAhead"
    static let range = 1...6

    /// Overdue work and everything due within the chosen number of weeks.
    static func filter(_ events: [CourseEvent], weeks: Int, now: Date) -> [CourseEvent] {
        let limit = now.addingTimeInterval(Double(weeks) * 7 * 24 * 60 * 60)
        return events.filter { event in
            // Module items without their own date span a week, so one that starts in time counts.
            let isWeekLong = event.id.hasPrefix("module-item-") && !event.hasTime
            return (isWeekLong ? event.due.addingTimeInterval(-6 * 24 * 60 * 60) : event.due) <= limit
        }
        .sorted { $0.due < $1.due }
    }
}

/// Heads-ups about what is close: deadlines, classes and crowded days.
nonisolated struct PreWarning: Identifiable, Equatable {
    let id: String
    let label: String
    let text: String
    let date: Date

    static let leadKey = "warningLeadHours"
    static let leadChoices = [24, 48, 72]
    /// Used when no preference says otherwise.
    static let heavyDay = 3
    static let headlineLimit = 3

    /// The few warnings worth a banner: heavy days, then deadlines, then lessons and classes.
    static func headlines(_ warnings: [PreWarning], limit: Int = headlineLimit) -> [PreWarning] {
        func rank(_ warning: PreWarning) -> Int {
            warning.id.hasPrefix("load-") ? 0 : warning.id.hasPrefix("due-") ? 1 : 2
        }
        let ordered = warnings.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.date < $1.date }
        // At most two heavy days, so other news still fits.
        var heavy = 0, seen = Set<String>()
        return ordered.filter { warning in
            if rank(warning) == 0 {
                heavy += 1
                if heavy > 2 { return false }
            }
            return seen.insert("\(warning.label)|\(warning.text)|\(warning.date)").inserted
        }
        .prefix(limit)
        .sorted { $0.date < $1.date }
    }

    /// - Parameters:
    ///   - deadlines: unfinished work.
    ///   - classes: other timed entries in the feeds, such as lessons.
    static func make(
        deadlines: [CourseEvent],
        classes: [CourseEvent],
        lessons: [CourseEvent] = [],
        now: Date,
        leadHours: Int,
        heavyDay: Int = PreWarning.heavyDay,
        otherDue: [Date] = [],
        calendar: Calendar = .current
    ) -> [PreWarning] {
        let lead = now.addingTimeInterval(Double(leadHours) * 60 * 60)
        func label(_ event: CourseEvent) -> String { event.subject ?? event.course ?? event.source.title }

        var warnings = deadlines
            .filter { $0.deadline(calendar: calendar) >= now && $0.due <= lead }
            .map { event in
                PreWarning(id: "due-\(event.source.rawValue)-\(event.id)", label: label(event), text: "\(event.title) is due", date: event.due)
            }
        warnings += classes
            .filter { $0.hasTime && $0.due >= now && $0.due <= lead }
            .map { event in
                PreWarning(id: "class-\(event.source.rawValue)-\(event.id)", label: label(event), text: event.title, date: event.due)
            }

        // Lessons are grouped, or a week's worth would bury everything else.
        let pending = Dictionary(grouping: lessons.filter { $0.deadline(calendar: calendar) >= now && $0.due <= lead }) { label($0) }
        warnings += pending.compactMap { name, items in
            items.map(\.due).min().map { due in
                PreWarning(id: "lessons-\(name)", label: name, text: "\(items.count) \(items.count == 1 ? "lesson" : "lessons") to view", date: due)
            }
        }

        // Reminders due that day add to the load.
        let today = calendar.startOfDay(for: now)
        let days = Dictionary(grouping: (deadlines.map(\.due) + otherDue).filter { $0 >= today }) {
            calendar.startOfDay(for: $0)
        }
        warnings += days.filter { $0.value.count >= heavyDay }.map { day, due in
            PreWarning(id: "load-\(Int(day.timeIntervalSince1970))", label: "Heavy day", text: "\(due.count) \(due.count == 1 ? "task" : "tasks")", date: day)
        }
        return warnings.sorted { $0.date < $1.date }
    }
}

/// How long a task is likely to take, matching one of the study presets.
nonisolated enum TaskEstimate {
    static func preset(for event: CourseEvent) -> StudyPreset {
        if event.isMajor { return .ultradian }
        if event.kind == .lesson { return .classic }
        let title = event.title.lowercased()
        if title.firstMatch(of: /\b(read|reading|flashcards?|review|revise|vocabulary|quiz)\b/) != nil {
            return .classic
        }
        return .deep
    }
}

/// Finds free time for study, around calendar events and before due dates.
nonisolated enum SlotFinder {
    struct Task {
        var id: String
        var due: Date
        var minutes: Int
    }

    static let perDay = 2
    private static let step: TimeInterval = 15 * 60

    /// Weekdays after school, weekends from late morning.
    static func studyHours(on day: Date, calendar: Calendar) -> DateInterval? {
        let isWeekend = calendar.isDateInWeekend(day)
        guard let start = calendar.date(bySettingHour: isWeekend ? 10 : 16, minute: isWeekend ? 0 : 0, second: 0, of: day),
              let end = calendar.date(bySettingHour: isWeekend ? 19 : 21, minute: 0, second: 0, of: day) else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// Gives each task its own slot, earliest due first. Tasks with no room are left out.
    /// - Parameter taken: slots already accepted, which also count towards the daily limit.
    static func suggest(
        for tasks: [Task],
        busy: [DateInterval],
        taken: [DateInterval] = [],
        perDay: Int = SlotFinder.perDay,
        breakMinutes: Int = 15,
        heavyDays: Set<Date> = [],
        now: Date,
        calendar: Calendar = .current
    ) -> [String: DateInterval] {
        let rest = TimeInterval(breakMinutes * 60)
        var blocked = busy + taken
        var used = Dictionary(grouping: taken) { calendar.startOfDay(for: $0.start) }.mapValues(\.count)
        var result: [String: DateInterval] = [:]
        // Half an hour's notice, rounded up to a quarter hour.
        let earliest = Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + 30 * 60) / step).rounded(.up) * step)

        for task in tasks.sorted(by: { $0.due < $1.due }) {
            let length = TimeInterval(task.minutes * 60)
            var day = calendar.startOfDay(for: now)
            // Two weeks is far enough to suggest ahead.
            search: for _ in 0..<14 {
                // A day already full of deadlines gets one slot at most.
                if used[day, default: 0] < (heavyDays.contains(day) ? 1 : perDay), let hours = studyHours(on: day, calendar: calendar) {
                    var start = max(hours.start, earliest)
                    while start.addingTimeInterval(length) <= min(hours.end, task.due) {
                        let slot = DateInterval(start: start, duration: length)
                        let clash = blocked.first { $0.start < slot.end.addingTimeInterval(rest) && $0.end.addingTimeInterval(rest) > slot.start }
                        if let clash {
                            let after = clash.end.addingTimeInterval(rest).timeIntervalSinceReferenceDate
                            start = Date(timeIntervalSinceReferenceDate: (after / step).rounded(.up) * step)
                        } else {
                            result[task.id] = slot
                            blocked.append(slot)
                            used[day, default: 0] += 1
                            break search
                        }
                    }
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return result
    }
}

/// Where to do a task.
nonisolated enum StudySpot {
    static let key = "study_spots"
    static let desk = "Desk + Quiet Focus"
    static let portal = "Browser / Pamoja Module"
    static let light = "Light Review / Couch"
    static let choices = [desk, portal, light, "Library"]

    static func suggestion(for event: CourseEvent, preferences: TaskPreferences = TaskPreferences()) -> String {
        let title = event.title.lowercased()
        // Writing and problem solving need a desk, whatever else the title says.
        if event.isMajor || title.firstMatch(of: /\b(essay|draft|paper|problem|exam|test|report|calculations?|coursework|project)s?\b/) != nil {
            return preferences.deskSpot
        }
        // Lesson titles such as "Camera Movement" say nothing about the setup needed.
        if event.kind == .lesson {
            return preferences.onlineSpot
        }
        if title.firstMatch(of: /\b(read|reading|flashcards?|review|revise|vocabulary|notes)\b/) != nil {
            return preferences.lightSpot
        }
        if event.source == .pamoja {
            return preferences.onlineSpot
        }
        return preferences.deskSpot
    }
}

/// This week's share of finished work for one course.
nonisolated struct CourseProgress: Identifiable, Equatable {
    let course: String
    /// Nil when nothing is due this week.
    let fraction: Double?
    let done: Int
    let total: Int
    /// The next unfinished item, this week or later.
    let next: CourseEvent?

    var id: String { course }

    /// - Parameter partial: the share of an unfinished item already done, from its sub-tasks.
    static func make(
        events: [CourseEvent],
        completed: Set<String>,
        partial: (CourseEvent) -> Double,
        now: Date,
        calendar: Calendar = .current
    ) -> [CourseProgress] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        let work = events.filter { $0.kind == .deadline }
        let groups = Dictionary(grouping: work) { $0.course ?? "Other" }
        // Courses with only lessons in the feed are still listed.
        let courses = Set(groups.keys).union(events.compactMap(\.course))

        return courses.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { course in
            let items = groups[course] ?? []
            let thisWeek = items.filter { $0.due >= week.start && $0.due < week.end }
            let score = thisWeek.reduce(0.0) { sum, event in
                sum + (completed.contains(event.id) ? 1 : min(1, max(0, partial(event))))
            }
            return CourseProgress(
                course: course,
                fraction: thisWeek.isEmpty ? nil : score / Double(thisWeek.count),
                done: thisWeek.count { completed.contains($0.id) },
                total: thisWeek.count,
                next: items
                    .filter { !completed.contains($0.id) && $0.due >= week.start }
                    .min { $0.due < $1.due }
            )
        }
    }
}
#endif
