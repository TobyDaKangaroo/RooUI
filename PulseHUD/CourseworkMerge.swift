#if os(macOS)
import Foundation

/// Which Pamoja courses belong in the Planner.
nonisolated enum CourseFilter {
    static func isOrientation(_ name: String?, code: String? = nil) -> Bool {
        [name, code].contains { $0?.localizedCaseInsensitiveContains("orientation") == true }
    }

    static func isShown(_ course: CanvasCourse, hidden: Set<String>) -> Bool {
        !isOrientation(course.name, code: course.course_code) && !hidden.contains(course.name ?? "")
    }

    /// For calendar feed entries, which name a course by its title or its code.
    static func isShown(feedCourse: String?, hidden: Set<String>, courses: [CanvasCourse]) -> Bool {
        guard let feedCourse else { return true }
        if isOrientation(feedCourse) || hidden.contains(feedCourse) { return false }
        let match = courses.first { $0.name == feedCourse || $0.course_code == feedCourse }
        return match.map { isShown($0, hidden: hidden) } ?? true
    }
}

/// Joins the calendar feeds and Canvas modules, listing each piece of work once.
nonisolated enum CourseworkMerge {
    /// Titles that differ only in case, spacing or punctuation are the same.
    static func key(_ title: String) -> String {
        // A trailing course tag is dropped; most titles have none.
        let plain = title.contains("[") ? title.replacing(/\[[^\]]*\]\s*$/, with: "") : title
        return plain.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    /// Whether a Pamoja calendar entry and a module item are the same work.
    static func isSame(_ event: CourseEvent, _ lesson: Lesson, courses: [CanvasCourse]) -> Bool {
        guard event.source == .pamoja else { return false }
        if lesson.type == "Assignment", let id = event.assignmentID, id == lesson.contentID { return true }
        guard key(event.title) == key(lesson.title) else { return false }
        if let name = event.course, let course = courses.first(where: { $0.name == name || $0.course_code == name }) {
            return course.id == lesson.courseID
        }
        // The feed named no course Canvas knows, so the dates have to agree.
        guard let week = lesson.week else { return true }
        return event.due >= week.start.addingTimeInterval(-86400) && event.due < week.end.addingTimeInterval(86400)
    }

    /// Module items by title and assignment number, so each entry is compared with a few, not all.
    private struct Index {
        private let byTitle: [String: [Lesson]]
        private let byAssignment: [Int: [Lesson]]

        init(_ lessons: [Lesson]) {
            byTitle = Dictionary(grouping: lessons) { CourseworkMerge.key($0.title) }
            byAssignment = Dictionary(grouping: lessons.filter { $0.type == "Assignment" && $0.contentID != nil }) { $0.contentID! }
        }

        func matches(_ event: CourseEvent, courses: [CanvasCourse]) -> [Lesson] {
            guard event.source == .pamoja else { return [] }
            let candidates = (byTitle[CourseworkMerge.key(event.title)] ?? []) + (event.assignmentID.flatMap { byAssignment[$0] } ?? [])
            return candidates.filter { CourseworkMerge.isSame(event, $0, courses: courses) }
        }
    }

    /// Module items that a calendar entry also covers.
    static func twins(of events: [CourseEvent], in lessons: [Lesson], courses: [CanvasCourse]) -> Set<Int> {
        let index = Index(lessons)
        return Set(events.flatMap { index.matches($0, courses: courses) }.map(\.id))
    }

    /// The module item behind each calendar entry that has one, by plan ID.
    static func pairs(of events: [CourseEvent], in lessons: [Lesson], courses: [CanvasCourse]) -> [String: Lesson] {
        let index = Index(lessons)
        return Dictionary(events.compactMap { event in index.matches(event, courses: courses).first.map { (event.planID, $0) } }) { first, _ in first }
    }

    /// - Parameters:
    ///   - open: unfinished calendar entries.
    ///   - done: calendar entries ticked off.
    ///   - modules: unfinished module items as stream entries.
    static func merge(
        open: [CourseEvent],
        done: [CourseEvent],
        modules: [CourseEvent],
        lessons: [Lesson],
        doneHere: Set<Int>,
        courses: [CanvasCourse],
        calendar: Calendar = .current
    ) -> [CourseEvent] {
        // A feed can list one task twice, as an event and as an assignment.
        var seen = Set<String>()
        let unique = open.filter {
            seen.insert("\($0.source.rawValue)|\($0.course ?? "")|\(key($0.title))|\(calendar.startOfDay(for: $0.due))").inserted
        }
        let viewed = Index(lessons.filter { $0.viewed == true || doneHere.contains($0.id) })
        let fromFeeds = unique.filter { viewed.matches($0, courses: courses).isEmpty }
        let covered = twins(of: fromFeeds + done, in: lessons, courses: courses)
        return fromFeeds + modules.filter { item in
            !covered.contains(Int(item.id.dropFirst("module-item-".count)) ?? -1)
        }
    }
}
#endif
