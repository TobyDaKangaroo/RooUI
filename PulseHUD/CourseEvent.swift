#if os(macOS)
import Foundation

/// Where coursework comes from.
nonisolated enum FeedSource: String, CaseIterable, Identifiable, Sendable {
    case managebac, pamoja

    var id: Self { self }
    var title: String { self == .managebac ? "ManageBac" : "Pamoja" }
    var hint: String {
        switch self {
        case .managebac: "ManageBac > My Workspace > Daily Calendar > Subscribe to Calendar"
        case .pamoja: "Pamoja Canvas > Calendar > Calendar Feed"
        }
    }
}

/// A calendar entry from a school feed, tagged with its source, subject and kind.
nonisolated struct CourseEvent: Identifiable, Equatable, Sendable {
    /// `lesson` is a Canvas module item to work through.
    enum Kind: Equatable, Sendable { case deadline, general, lesson }

    let id: String
    let source: FeedSource
    /// The course as the feed names it, for grouping.
    let course: String?
    let title: String
    let subject: String?
    let kind: Kind
    /// Summative work, exams, and IA, EE or TOK tasks.
    let isMajor: Bool
    let due: Date
    let hasTime: Bool
    let url: URL?
    /// Words in the feed's description, for the reading estimate.
    var words = 0

    init(_ event: ICalEvent, source: FeedSource = .managebac) {
        id = event.uid
        self.source = source
        due = event.start
        hasTime = event.hasTime
        url = event.url
        words = ReadingEstimate.words(inHTML: event.details)
        (subject, title) = Self.split(event.summary)
        // Canvas puts the course in brackets after the title.
        let bracket = event.summary.firstMatch(of: /\[([^\]]+)\]/).map { String($0.1).trimmingCharacters(in: .whitespaces) }
        course = bracket ?? subject

        let summary = event.summary
        let isSummative = event.details.lowercased().contains("summative")
        // Acronyms are matched in capitals only.
        let isCore = summary.firstMatch(of: /\b(IA|EE|TOK)\b/) != nil
            || summary.lowercased().firstMatch(of: /internal assessment|extended essay|theory of knowledge/) != nil
        isMajor = isCore || isSummative
            || summary.lowercased().firstMatch(of: /\b(summative|exams?|examination|mock)\b/) != nil

        // Canvas marks assignments in the UID and the link fragment.
        let isTaskLink = event.url?.path().contains("tasks") == true
            || event.uid.hasPrefix("event-assignment")
            || event.url?.fragment()?.hasPrefix("assignment") == true
        let hasTaskWord = summary.lowercased().firstMatch(
            of: /\b(test|quiz|assessment|formative|deadline|due|submit|submission|essay|draft|paper|report|coursework|assignment|homework|project|presentation|oral|portfolio|exhibition)s?\b/
        ) != nil
        kind = isMajor || isTaskLink || hasTaskWord ? .deadline : .general
    }

    /// The deadline itself. All-day items stay current until the day ends.
    func deadline(calendar: Calendar = .current) -> Date {
        hasTime ? due : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due)) ?? due
    }

    /// Events from the start of this week (or yesterday, if earlier) through the next 60 days.
    /// Earlier days of the week are kept for the weekly completion figure.
    static func upcoming(_ events: [ICalEvent], now: Date, source: FeedSource = .managebac, calendar: Calendar = .current) -> [CourseEvent] {
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
              let week = calendar.dateInterval(of: .weekOfYear, for: now),
              case let first = min(yesterday, week.start),
              let limit = calendar.date(byAdding: .day, value: 61, to: today) else { return [] }
        var seen = Set<String>()
        return events
            .filter { $0.start >= first && $0.start < limit && seen.insert($0.uid).inserted }
            .map { CourseEvent($0, source: source) }
            .sorted { $0.due < $1.due }
    }

    // MARK: Subject tags

    private static let subjects: [(pattern: String, name: String)] = [
        ("theory of knowledge|tok", "TOK"), ("extended essay|ee", "EE"), ("cas", "CAS"),
        ("math(s|ematics)?", "Math"), ("biology", "Biology"), ("chemistry", "Chemistry"), ("physics", "Physics"),
        ("computer science", "Computer Science"), ("environmental systems|ess", "ESS"),
        ("economics", "Economics"), ("business( management)?", "Business"), ("psychology", "Psychology"),
        ("history", "History"), ("geography", "Geography"), ("global politics", "Global Politics"),
        ("philosophy", "Philosophy"), ("english", "English"), ("swedish|svenska", "Swedish"),
        ("french", "French"), ("spanish", "Spanish"), ("german", "German"), ("mandarin|chinese", "Chinese"),
        ("visual arts?", "Visual Arts"), ("theatre", "Theatre"), ("music", "Music"),
    ]

    /// Compiled once: this runs for every module item.
    private static let subjectPatterns: [(NSRegularExpression, String)] = subjects.compactMap { subject in
        (try? NSRegularExpression(pattern: "\\b(\(subject.pattern))\\b", options: .caseInsensitive)).map { ($0, subject.name) }
    }

    private static func knownSubject(_ text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        return subjectPatterns.first { $0.0.firstMatch(in: text, range: range) != nil }?.1
    }

    private static func hasLevel(_ text: String) -> Bool {
        text.firstMatch(of: /\b(DP|MYP|IB|HL|SL)\b/) != nil
    }

    /// The badge for a tag: a known subject, or the tag without its course levels.
    private static func badge(_ tag: String) -> String? {
        if let known = knownSubject(tag) { return known }
        let cleaned = tag
            .replacing(/\b(IB|DP|MYP|HL|SL|Grade|Year)\b\s*\d*/, with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " /-–|:()").union(.whitespaces))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Separates `[DP Biology] Lab report` or `HL Physics - IA Draft` into subject and title.
    static func split(_ summary: String) -> (subject: String?, title: String) {
        let summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = summary.isEmpty ? "Untitled" : summary

        func tidy(_ text: String) -> String {
            let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–|:"))
            return trimmed.isEmpty ? fallback : trimmed
        }

        if let match = summary.firstMatch(of: /\[([^\]]+)\]/) {
            var rest = summary
            rest.removeSubrange(match.range)
            return (badge(String(match.1)), tidy(rest))
        }
        // A trailing class name, such as "Unit test (IB DP Biology HL)".
        if let match = summary.firstMatch(of: /\(((?:[^()]|\([^()]*\))+)\)\s*$/) {
            let tag = String(match.1)
            if hasLevel(tag) || knownSubject(tag) != nil {
                return (badge(tag), tidy(String(summary[..<match.range.lowerBound])))
            }
        }
        if let match = summary.firstMatch(of: /\s[-–|]\s|:\s/) {
            let prefix = String(summary[..<match.range.lowerBound])
            // Only a prefix that names a course counts, so "Sports day - Year 12" stays whole.
            if prefix.count <= 40, hasLevel(prefix) || knownSubject(prefix) != nil {
                return (badge(prefix), tidy(String(summary[match.range.upperBound...])))
            }
        }
        return (knownSubject(summary), fallback)
    }
}
#endif
