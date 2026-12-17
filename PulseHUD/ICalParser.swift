#if os(macOS)
import Foundation

/// One `VEVENT` from an iCalendar feed.
nonisolated struct ICalEvent: Equatable, Sendable {
    var uid = ""
    var summary = ""
    var details = ""
    var url: URL?
    var start = Date.distantPast
    var end: Date?
    /// False for all-day events.
    var hasTime = true
}

/// Reads the parts of an `.ics` feed (RFC 5545) that PulseHUD uses.
/// Recurrence rules are not expanded: only an event's own date is read.
nonisolated enum ICalParser {
    static func parse(_ data: Data, timeZone: TimeZone = .current) -> [ICalEvent] {
        var events: [ICalEvent] = []
        var event: ICalEvent?
        var hasStart = false
        var isCancelled = false
        /// Depth of components inside an event, such as alarms, whose fields are not the event's.
        var nested = 0

        for line in unfold(data) {
            guard let (name, parameters, value) = property(line) else { continue }
            switch (name, value.uppercased()) {
            case ("BEGIN", "VEVENT"):
                event = ICalEvent()
                hasStart = false
                isCancelled = false
                nested = 0
                continue
            case ("BEGIN", _) where event != nil:
                nested += 1
                continue
            case ("END", "VEVENT"):
                if var finished = event, hasStart, !isCancelled {
                    if finished.uid.isEmpty {
                        finished.uid = "\(finished.summary)@\(Int(finished.start.timeIntervalSince1970))"
                    }
                    events.append(finished)
                }
                event = nil
                continue
            case ("END", _) where nested > 0:
                nested -= 1
                continue
            default:
                break
            }
            guard event != nil, nested == 0 else { continue }

            switch name {
            case "UID": event?.uid = value
            case "SUMMARY": event?.summary = unescape(value)
            case "DESCRIPTION": event?.details = unescape(value)
            case "URL": event?.url = URL(string: value)
            case "STATUS": isCancelled = value.uppercased() == "CANCELLED"
            case "DTSTART":
                if let (date, hasTime) = date(value, parameters: parameters, timeZone: timeZone) {
                    event?.start = date
                    event?.hasTime = hasTime
                    hasStart = true
                }
            case "DTEND": event?.end = date(value, parameters: parameters, timeZone: timeZone)?.0
            default: break
            }
        }
        return events
    }

    /// Joins folded lines. Folding counts bytes and can split a character,
    /// so this happens before the text is decoded.
    private static func unfold(_ data: Data) -> [String] {
        var lines: [[UInt8]] = []
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            var line = Array(raw)
            if line.last == UInt8(ascii: "\r") { line.removeLast() }
            if let first = line.first, first == UInt8(ascii: " ") || first == UInt8(ascii: "\t"), !lines.isEmpty {
                lines[lines.count - 1].append(contentsOf: line.dropFirst())
            } else {
                lines.append(line)
            }
        }
        return lines.map { String(decoding: $0, as: UTF8.self) }
    }

    /// Splits `NAME;PARAM=x:value`. A colon inside a quoted parameter does not end the name.
    private static func property(_ line: String) -> (String, [String: String], String)? {
        var isQuoted = false
        for index in line.indices {
            if line[index] == "\"" { isQuoted.toggle() }
            guard line[index] == ":", !isQuoted else { continue }
            let head = line[..<index].split(separator: ";")
            guard let name = head.first else { return nil }
            var parameters: [String: String] = [:]
            for part in head.dropFirst() {
                let pair = part.split(separator: "=", maxSplits: 1)
                if pair.count == 2 {
                    parameters[pair[0].uppercased()] = pair[1].trimmingCharacters(in: ["\""])
                }
            }
            return (name.uppercased(), parameters, String(line[line.index(after: index)...]))
        }
        return nil
    }

    /// `20261220`, `20261220T235900` or `20261220T235900Z`.
    private static func date(_ value: String, parameters: [String: String], timeZone: TimeZone) -> (Date, Bool)? {
        let digits = value.filter(\.isNumber)
        guard digits.count == 8 || digits.count == 14 else { return nil }
        func number(_ offset: Int, _ length: Int) -> Int? {
            Int(digits.dropFirst(offset).prefix(length))
        }
        var calendar = Calendar(identifier: .gregorian)
        if value.hasSuffix("Z") {
            calendar.timeZone = .gmt
        } else {
            calendar.timeZone = parameters["TZID"].flatMap(TimeZone.init(identifier:)) ?? timeZone
        }
        let hasTime = digits.count == 14
        let components = DateComponents(
            year: number(0, 4), month: number(4, 2), day: number(6, 2),
            hour: hasTime ? number(8, 2) : 0, minute: hasTime ? number(10, 2) : 0, second: hasTime ? number(12, 2) : 0
        )
        return calendar.date(from: components).map { ($0, hasTime) }
    }

    private static func unescape(_ value: String) -> String {
        var result = ""
        var isEscaped = false
        for character in value {
            if isEscaped {
                result.append(character == "n" || character == "N" ? "\n" : character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}
#endif
