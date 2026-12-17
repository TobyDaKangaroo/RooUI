#if os(macOS)
import Foundation

/// The parts of Canvas's API responses that PulseHUD reads.
nonisolated struct CanvasCourse: Codable, Equatable, Sendable {
    var id: Int
    var name: String?
    var course_code: String?
    var grading_standard_id: Int?
}

nonisolated struct CanvasItem: Codable, Equatable, Sendable, Identifiable {
    struct Requirement: Codable, Equatable, Sendable {
        var completed: Bool?
    }
    struct Details: Codable, Equatable, Sendable {
        var due_at: String?
    }

    var id: Int
    var title: String
    var type: String?
    var content_id: Int?
    var html_url: String?
    var completion_requirement: Requirement?
    var content_details: Details?

    var isHeader: Bool { type == "SubHeader" }
    var due: Date? { content_details?.due_at.flatMap { try? Date($0, strategy: .iso8601) } }
}

nonisolated struct CanvasModule: Codable, Equatable, Sendable, Identifiable {
    var id: Int
    var name: String
    var position: Int?
    var state: String?
    var items_count: Int?
    var items: [CanvasItem]?
}

nonisolated struct CanvasCourseContent: Codable, Equatable, Sendable {
    var course: CanvasCourse
    var modules: [CanvasModule]

    var name: String { course.name ?? "Course \(course.id)" }
}

/// Reads dates out of module headings such as `Week 14 ( 16 Dec — 22 Dec )`.
nonisolated enum WeekHeader {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// The week's days, from the start of the first to the end of the last. Nil for headings without dates.
    static func range(in title: String, now: Date, calendar: Calendar = .current) -> DateInterval? {
        var days: [(day: Int, month: Int)] = []
        // Either "16 Dec" or "Dec 16".
        let pattern = /\b(?:(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]{3,9})|([A-Za-z]{3,9})\.?\s+(\d{1,2}))\b/
        for match in title.matches(of: pattern) {
            let dayText = match.1 ?? match.4
            let monthText = match.2 ?? match.3
            guard let dayText, let monthText, let day = Int(dayText), (1...31).contains(day),
                  let index = months.firstIndex(of: String(monthText.lowercased().prefix(3))) else { continue }
            days.append((day, index + 1))
        }
        guard let first = days.first, let last = days.last else { return nil }

        // Headings carry no year. School years run from August to July.
        let today = calendar.dateComponents([.year, .month], from: now)
        guard let year = today.year, let month = today.month else { return nil }
        let startOfSchoolYear = month >= 8 ? year : year - 1
        let startYear = first.month >= 8 ? startOfSchoolYear : startOfSchoolYear + 1
        let endYear = last.month < first.month ? startYear + 1 : startYear

        guard let start = calendar.date(from: DateComponents(year: startYear, month: first.month, day: first.day)),
              let lastDay = calendar.date(from: DateComponents(year: endYear, month: last.month, day: last.day)),
              let end = calendar.date(byAdding: .day, value: 1, to: lastDay),
              end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// One lesson or checkpoint, placed in a course and, where the headings say so, a week.
nonisolated struct Lesson: Identifiable, Equatable, Sendable {
    var id: Int
    var courseID: Int
    var course: String
    var heading: String
    var week: DateInterval?
    var title: String
    var type: String?
    var contentID: Int?
    var url: URL?
    var due: Date?
    /// Nil when Canvas does not track completion for this item.
    var viewed: Bool?
    /// Worked out once per course, as parsing it for every item is slow.
    var subject: String?

    /// Every item of every module, in course order. Week subheadings apply to the items below them.
    static func make(from courses: [CanvasCourseContent], now: Date, calendar: Calendar = .current) -> [Lesson] {
        courses.flatMap { content in
            let subject = CourseEvent.split("[\(content.name)] x").subject
            return content.modules.sorted { ($0.position ?? 0) < ($1.position ?? 0) }.flatMap { module -> [Lesson] in
                var heading = module.name
                var week = WeekHeader.range(in: module.name, now: now, calendar: calendar)
                var lessons: [Lesson] = []
                for item in module.items ?? [] {
                    if item.isHeader {
                        if let range = WeekHeader.range(in: item.title, now: now, calendar: calendar) {
                            (heading, week) = (item.title, range)
                        }
                        continue
                    }
                    let viewed: Bool? = module.state == "completed" ? true : item.completion_requirement.map { $0.completed == true }
                    lessons.append(Lesson(
                        id: item.id, courseID: content.course.id, course: content.name,
                        heading: heading, week: week, title: item.title, type: item.type,
                        contentID: item.content_id, url: item.html_url.flatMap { URL(string: $0) },
                        due: item.due, viewed: viewed, subject: subject
                    ))
                }
                return lessons
            }
        }
    }
}

/// What the Pamoja Classes section shows for one course: the current week's items and how many are done.
nonisolated struct ClassWeek: Identifiable, Equatable, Sendable {
    var id: Int
    var course: String
    var heading: String?
    var lessons: [Lesson]
    var done: Int
    var total: Int
    /// The first unviewed item of this week, or else of a later or undated one.
    var next: Lesson?

    var fraction: Double? { total == 0 ? nil : Double(done) / Double(total) }

    /// - Parameter doneHere: items ticked off in PulseHUD, counted as viewed.
    static func make(
        courses: [CanvasCourseContent],
        lessons: [Lesson],
        doneHere: Set<Int>,
        now: Date,
        calendar: Calendar = .current
    ) -> [ClassWeek] {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)
        return courses.map { content in
            let own = lessons.filter { $0.courseID == content.course.id }
            let dated = own.filter { $0.week != nil }
            // The week containing today, else one overlapping this calendar week, else the next one.
            let current = dated.first { $0.week!.start <= now && now < $0.week!.end }
                ?? dated.first { lesson in thisWeek.map { lesson.week!.start < $0.end && lesson.week!.end > $0.start } ?? false }
                ?? dated.filter { $0.week!.start > now }.min { $0.week!.start < $1.week!.start }
            // Courses without dated headings show the first module with something left.
            let fallback = dated.isEmpty ? own.first { $0.viewed != true && !doneHere.contains($0.id) } : nil
            let heading = current?.heading ?? fallback?.heading
            let shown = own.filter { $0.heading == heading && $0.week == current?.week }
            let tracked = shown.filter { $0.viewed != nil || doneHere.contains($0.id) }
            let isLeft = { (lesson: Lesson) in lesson.viewed != true && !doneHere.contains(lesson.id) }

            return ClassWeek(
                id: content.course.id,
                course: content.name,
                heading: heading,
                lessons: shown,
                done: tracked.count { !isLeft($0) },
                total: tracked.count,
                next: shown.first(where: isLeft)
                    ?? own.first { isLeft($0) && ($0.week.map { week in current?.week.map { week.start >= $0.end } ?? false } ?? false) }
            )
        }
        .sorted { $0.course.localizedStandardCompare($1.course) == .orderedAscending }
    }
}

extension CourseEvent {
    /// A module item in the coursework stream, due at its own date or by the end of its week.
    nonisolated init?(lesson: Lesson, calendar: Calendar = .current, fallbackDue: Date? = nil) {
        let endOfWeek = lesson.week.flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) }
        guard let due = lesson.due ?? endOfWeek ?? fallbackDue else { return nil }
        id = "module-item-\(lesson.id)"
        source = .pamoja
        course = lesson.course
        subject = lesson.subject
        title = lesson.title
        kind = lesson.type == "Assignment" || lesson.type == "Quiz" ? .deadline : .lesson
        isMajor = false
        self.due = due
        hasTime = lesson.due != nil
        url = lesson.url
    }

    /// Canvas's number for an assignment that came from the calendar feed.
    nonisolated var assignmentID: Int? {
        id.hasPrefix("event-assignment-") ? Int(id.dropFirst("event-assignment-".count)) : nil
    }
}
#endif
