#if os(macOS)
import Foundation

/// A teacher's mark or comment, from Canvas or typed in by the student.
nonisolated struct FeedbackItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var subject: String
    var title: String
    var score: String?
    var comment: String?
    var date: Date
    var url: URL?
    var isOwnNote = false

    static let ownKey = "feedback_notes"
    static let limit = 30

    static func loadNotes(from defaults: UserDefaults = .standard) -> [FeedbackItem] {
        defaults.data(forKey: ownKey).flatMap { try? JSONDecoder().decode([FeedbackItem].self, from: $0) } ?? []
    }

    static func saveNotes(_ notes: [FeedbackItem], to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(notes), forKey: ownKey)
    }

    static func newest(_ items: [FeedbackItem]) -> [FeedbackItem] {
        Array(items.sorted { $0.date > $1.date }.prefix(limit))
    }
}

/// The parts of a Canvas submission that feedback is made from.
nonisolated struct CanvasSubmission: Codable, Sendable {
    struct Comment: Codable, Sendable {
        var author_id: Int?
        var author_name: String?
        var comment: String?
        var created_at: String?
    }
    struct Assignment: Codable, Sendable {
        var name: String?
        var points_possible: Double?
        var html_url: String?
    }

    var id: Int
    var user_id: Int?
    var score: Double?
    var grade: String?
    var graded_at: String?
    var submission_comments: [Comment]?
    var assignment: Assignment?

    /// Nil when there is neither a mark nor a word from someone else.
    func feedback(course: CanvasCourse) -> FeedbackItem? {
        let teacher = (submission_comments ?? [])
            .filter { $0.author_id != user_id && $0.comment?.isEmpty == false }
            .max { ($0.created_at ?? "") < ($1.created_at ?? "") }
        guard score != nil || grade != nil || teacher != nil,
              let name = assignment?.name,
              let date = [teacher?.created_at, graded_at].compactMap({ $0.flatMap { try? Date($0, strategy: .iso8601) } }).max()
        else { return nil }

        var mark = grade
        if let score, let possible = assignment?.points_possible, possible > 0 {
            mark = "\(score.formatted())/\(possible.formatted())"
        }
        return FeedbackItem(
            id: "canvas-\(id)",
            subject: CourseLabel.short(name: course.name ?? "Pamoja", code: course.course_code),
            title: name,
            score: mark,
            comment: teacher?.comment,
            date: date,
            url: assignment?.html_url.flatMap { URL(string: $0) }
        )
    }
}

/// Canvas tokens are replaced every 30 days.
nonisolated enum TokenExpiry {
    static let lifetime = 30
    static let warnBelow = 5
    static let settingsPage = URL(string: "https://pamojaeducation.instructure.com/profile/settings")!

    static func daysLeft(savedAt: Date, now: Date, calendar: Calendar = .current) -> Int {
        let used = calendar.dateComponents([.day], from: calendar.startOfDay(for: savedAt), to: calendar.startOfDay(for: now)).day ?? 0
        return lifetime - used
    }

    /// Nil when there is nothing to say.
    static func warning(savedAt: Date?, rejected: Bool, now: Date) -> String? {
        if rejected { return "Canvas rejected your token. Replace it to keep Pamoja up to date." }
        guard let savedAt else { return nil }
        let left = daysLeft(savedAt: savedAt, now: now)
        if left <= 0 { return "Your Canvas token is 30 days old. Replace it now." }
        return left < warnBelow ? "Your Canvas token needs replacing in \(left) \(left == 1 ? "day" : "days")." : nil
    }
}

/// One card on the break screen.
nonisolated struct CatchUpItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case deadline, feedback, heavyDay, lesson }

    var id: String
    var kind: Kind
    var title: String
    var detail: String
    /// The study target "Add to Next Sprint" selects, when there is one.
    var targetID: String?
    var url: URL?

    static let limit = 5

    /// - Parameters:
    ///   - knownWork: plan IDs that existed when the sprint began.
    ///   - knownFeedback: feedback IDs that existed then.
    ///   - dismissed: cards already dealt with.
    static func make(
        coursework: [CourseEvent],
        feedback: [FeedbackItem],
        warnings: [PreWarning],
        nextLessons: [Lesson],
        knownWork: Set<String>,
        knownFeedback: Set<String>,
        dismissed: Set<String>
    ) -> [CatchUpItem] {
        var items = coursework
            .filter { $0.kind == .deadline && !knownWork.contains($0.planID) }
            .map {
                CatchUpItem(id: $0.planID, kind: .deadline, title: $0.title,
                            detail: "New \($0.source.title) deadline · \($0.due.formatted(date: .abbreviated, time: .omitted))",
                            targetID: $0.planID, url: $0.url)
            }
        items += feedback
            .filter { !$0.isOwnNote && !knownFeedback.contains($0.id) }
            .map {
                CatchUpItem(id: $0.id, kind: .feedback, title: $0.title,
                            detail: ["New feedback", $0.subject, $0.score].compactMap(\.self).joined(separator: " · "), url: $0.url)
            }
        items += warnings.filter { $0.id.hasPrefix("load-") }.prefix(1).map {
            CatchUpItem(id: $0.id, kind: .heavyDay, title: "Heavy day coming",
                        detail: "\($0.text) on \($0.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))")
        }
        items += nextLessons.prefix(2).map {
            CatchUpItem(id: "lesson-\($0.id)", kind: .lesson, title: $0.title, detail: "Next up in \($0.course)",
                        targetID: "pamoja-module-item-\($0.id)", url: $0.url)
        }
        return Array(items.filter { !dismissed.contains($0.id) }.prefix(limit))
    }
}
#endif
