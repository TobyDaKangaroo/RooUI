#if os(macOS)
import Foundation

/// Pulls a due date out of a line such as "Essay outline friday 5pm".
nonisolated enum CaptureParser {
    struct Result: Equatable {
        var title: String
        var due: Date?
        /// False for a date alone, such as "tomorrow", which stays a reminder for the day.
        var hasTime = false
    }

    private static let timeWords = /\d\s*(am|pm)\b|\d:\d\d|\b(noon|midnight|morning|afternoon|evening|tonight)\b/

    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> Result {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = Result(title: line)
        guard !line.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return plain }

        let whole = NSRange(line.startIndex..., in: line)
        // The last date wins: "Read chapter 4 on 12 May, due friday" means friday.
        guard let match = detector.matches(in: line, range: whole).last(where: { ($0.date ?? .distantPast) >= calendar.startOfDay(for: now) }),
              let due = match.date, let range = Range(match.range, in: line) else { return plain }

        var before = String(line[..<range.lowerBound])
        let after = String(line[range.upperBound...])
        // "...by friday": the joining word goes with the date.
        before = before.replacing(/\s*\b(by|on|at|due|before|until|for)\s*$/.ignoresCase(), with: "")
        let title = (before + " " + after)
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–:"))
        guard !title.isEmpty else { return plain }

        let hasTime = line[range].lowercased().firstMatch(of: timeWords) != nil
        return Result(title: title, due: due, hasTime: hasTime)
    }
}

/// What kind of thing is being captured.
enum CaptureKind: String, CaseIterable, Identifiable {
    case task = "Task", feedback = "Feedback"

    var id: Self { self }
    var symbol: String { self == .task ? "checklist" : "text.bubble" }
}
#endif
