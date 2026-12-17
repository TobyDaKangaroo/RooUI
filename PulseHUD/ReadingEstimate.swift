#if os(macOS)
import Foundation

/// Reading time from a word count, at a student's pace for study material.
nonisolated enum ReadingEstimate {
    static let wordsPerMinute = 225
    /// Below this a page is a heading or a sign-in form, not something to read.
    static let minimumWords = 40

    static func minutes(words: Int) -> Int? {
        words >= minimumWords ? max(1, Int((Double(words) / Double(wordsPerMinute)).rounded(.up))) : nil
    }

    static func words(inHTML text: String) -> Int {
        text.replacing(/<[^>]+>/, with: " ").split(whereSeparator: \.isWhitespace).count
    }

    static func label(minutes: Int) -> String {
        let size = minutes < 5 ? "Short" : minutes < 15 ? "Medium" : "Long"
        return "\(size) read · \(minutes) min"
    }
}
#endif
