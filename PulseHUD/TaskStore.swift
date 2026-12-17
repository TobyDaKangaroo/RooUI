#if os(macOS)
import Foundation

/// Something a study sprint can be for.
nonisolated struct StudyTarget: Identifiable, Equatable, Sendable {
    enum Group: String, CaseIterable, Sendable {
        case upNext = "Up Next", pamoja = "Pamoja Lessons", managebac = "ManageBac Deadlines"
        case reminders = "Reminders", core = "IB Core"
    }

    var entry: Deadline
    var group: Group
    var tag: String?
    var week: String?
    /// Only for Canvas items whose completion is tracked.
    var viewed: Bool?
    var url: URL?
    /// Lowercased text the search field matches.
    var search: String

    var id: String { entry.id }

    init(entry: Deadline, group: Group, tag: String? = nil, week: String? = nil, viewed: Bool? = nil, url: URL? = nil) {
        self.entry = entry
        self.group = group
        self.tag = tag
        self.week = week
        self.viewed = viewed
        self.url = url
        search = [entry.title, tag, week].compactMap(\.self).joined(separator: " ").lowercased()
    }

    /// Every word of the query has to appear.
    func matches(_ query: String) -> Bool {
        query.lowercased().split(separator: " ").allSatisfy { search.contains($0) }
    }

    /// - Parameters:
    ///   - coursework: unfinished work, already merged and filtered.
    ///   - lessons: items of the courses that are switched on, viewed ones included.
    static func make(
        upNext: [Deadline],
        coursework: [CourseEvent],
        lessons: [Lesson],
        done: Set<Int>,
        codes: [Int: String],
        reminders: [ReminderItem],
        milestones: [Milestone],
        now: Date,
        pairs: [String: Lesson] = [:]
    ) -> [StudyTarget] {
        var targets: [StudyTarget] = []
        var listed = Set<String>()
        func add(_ target: StudyTarget) {
            if listed.insert(target.id).inserted { targets.append(target) }
        }

        let byItem = Dictionary(lessons.map { ("pamoja-module-item-\($0.id)", $0) }) { first, _ in first }
            .merging(pairs) { first, _ in first }
        // A lesson that is also a calendar entry is offered once, as that entry.
        let paired = Set(pairs.values.map(\.id))
        func target(_ entry: Deadline, _ group: Group) -> StudyTarget {
            switch entry {
            case .reminder(let item):
                return StudyTarget(entry: entry, group: group, tag: item.list)
            case .milestone(let milestone):
                return StudyTarget(entry: entry, group: group, tag: milestone.kind.rawValue)
            case .course(let event):
                if let lesson = byItem[entry.id] {
                    return StudyTarget(
                        entry: entry, group: group,
                        tag: CourseLabel.short(name: lesson.course, code: codes[lesson.courseID]),
                        week: CourseLabel.week(lesson.heading),
                        viewed: done.contains(lesson.id) ? true : lesson.viewed,
                        url: lesson.url
                    )
                }
                let tag = [event.subject ?? event.source.title, CourseLabel.level(event.course)].compactMap(\.self).joined(separator: " ")
                return StudyTarget(entry: entry, group: group, tag: tag, url: event.url)
            }
        }

        for entry in upNext.prefix(5) { add(target(entry, .upNext)) }

        // Lessons from this week on come first, then anything unviewed from before.
        let cutoff = now.addingTimeInterval(-7 * 24 * 60 * 60)
        let ordered = lessons.sorted { a, b in
            func rank(_ lesson: Lesson) -> Int {
                if let week = lesson.week, week.end >= cutoff { return lesson.viewed == true ? 1 : 0 }
                return lesson.viewed == true ? 3 : 2
            }
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return (a.week?.start ?? .distantFuture) < (b.week?.start ?? .distantFuture)
        }
        // Pamoja calendar assignments belong with the lessons.
        for event in coursework where event.source == .pamoja && !event.id.hasPrefix("module-item-") {
            add(target(.course(event), .pamoja))
        }
        for lesson in ordered where !paired.contains(lesson.id) {
            if let event = CourseEvent(lesson: lesson, fallbackDue: .distantFuture) {
                add(target(.course(event), .pamoja))
            }
        }
        for event in coursework.sorted(by: { $0.due < $1.due }) where event.source == .managebac {
            add(target(.course(event), .managebac))
        }
        for item in reminders { add(target(.reminder(item), .reminders)) }
        for milestone in milestones where !milestone.isDone { add(target(.milestone(milestone), .core)) }
        return targets
    }
}

/// Everything the screens show about tasks, worked out once when the data changes.
nonisolated struct TaskSnapshot: Equatable, Sendable {
    var coursework: [CourseEvent] = []
    var doneLessons: Set<Int> = []
    var deadlines: [Deadline] = []
    var warnings: [PreWarning] = []
    var suggestions: [String: DateInterval] = [:]
    var targets: [StudyTarget] = []
    var classWeeks: [ClassWeek] = []
    var countdown: Countdown?
    var isCrunchWeek = false
    var catchUp: [CatchUpItem] = []
    /// Subject names the practice-material card can offer.
    var subjects: [String] = []
    var rings: [SubjectRing] = []
    var countdowns: [Countdown] = []
    /// Work per subject and level within the horizon, heaviest first.
    var load: [String] = []
}
#endif
