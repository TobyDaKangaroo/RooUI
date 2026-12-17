#if os(macOS)
import Foundation

/// A subject's share of this week's work done, for the Home rings.
nonisolated struct SubjectRing: Identifiable, Equatable, Sendable {
    let label: String
    let level: String?
    let isPamoja: Bool
    let fraction: Double
    let done: Int
    let total: Int

    var id: String { label }

    static func make(events: [CourseEvent], completed: Set<String>, now: Date) -> [SubjectRing] {
        let pamoja = Set(events.filter { $0.source == .pamoja }.compactMap(\.course))
        return CourseProgress.make(events: events, completed: completed, partial: { _ in 0 }, now: now).compactMap { progress in
            guard let fraction = progress.fraction, progress.total > 0 else { return nil }
            return SubjectRing(
                label: CourseLabel.short(name: progress.course, code: nil), level: CourseLabel.level(progress.course),
                isPamoja: pamoja.contains(progress.course), fraction: fraction, done: progress.done, total: progress.total
            )
        }
    }
}

extension Countdown {
    /// IA, EE, TOK and mock dates, soonest first.
    static func upcoming(events: [CourseEvent], milestones: [Milestone], now: Date, limit: Int) -> [Countdown] {
        let fromFeeds = events.filter { event in
            event.kind == .deadline
                && (event.isMajor || CoreKind.of(event.title) != nil || event.title.localizedCaseInsensitiveContains("mock"))
        }
        .map { Countdown(title: $0.title, due: $0.due) }
        let own = milestones.filter { !$0.isDone }.map { Countdown(title: $0.title, due: $0.due) }
        return Array((fromFeeds + own).filter { $0.due >= now }.sorted { $0.due < $1.due }.prefix(limit))
    }

    var kindLabel: String {
        if let core = CoreKind.of(title) { return core.rawValue }
        return title.localizedCaseInsensitiveContains("mock") ? "Mock" : "Exam"
    }
}
#endif
