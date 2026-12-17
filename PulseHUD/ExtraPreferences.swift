#if os(macOS)
import Foundation

/// Internal Assessments, the Extended Essay and Theory of Knowledge.
nonisolated enum CoreKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ia = "IA", ee = "EE", tok = "TOK"

    var id: Self { self }

    static func of(_ title: String) -> CoreKind? {
        // Acronyms only count in capitals.
        if title.firstMatch(of: /\bIA\b/) != nil || title.localizedCaseInsensitiveContains("internal assessment") { return .ia }
        if title.firstMatch(of: /\bEE\b/) != nil || title.localizedCaseInsensitiveContains("extended essay") { return .ee }
        if title.firstMatch(of: /\bTOK\b/) != nil || title.localizedCaseInsensitiveContains("theory of knowledge") { return .tok }
        return nil
    }
}

/// An IA, EE or TOK date the student adds, for feeds that leave them out.
nonisolated struct Milestone: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var title: String
    var kind: CoreKind
    var due: Date
    var isDone = false
}

nonisolated enum GradeDisplay: String, CaseIterable, Identifiable, Sendable {
    case percentages, ib, both

    var id: Self { self }
    var title: String {
        switch self {
        case .percentages: "Percentages"
        case .ib: "IB /7 Average"
        case .both: "Both"
        }
    }
}

/// Optional IB features and clutter controls. Everything extra starts switched off.
nonisolated struct ExtraPreferences: Codable, Equatable, Sendable {
    static let key = "extra_preferences"

    var isCompact = false
    var tracksCore = false
    var showsLevels = false
    var showsCountdown = false
    var showsWeather = true
    var showsEnergy = true
    var showsMusic = true
    var showsBluetooth = true
    var milestones: [Milestone] = []
    // Optional, so choices saved by earlier versions still load.
    /// Nil until answered, which keeps Pamoja visible.
    var takesPamoja: Bool?
    var pausesSyncWhenLow: Bool?
    /// QNH in hPa and wind in knots on the weather card. Nil is off.
    var advancedWeather: Bool?
    var showsAdvancedWeather: Bool { advancedWeather == true }
    /// How class grades read: percentages, IB 1 to 7 averages, or both. Nil is percentages.
    var gradeDisplay: String?
    var gradeMode: GradeDisplay { gradeDisplay.flatMap(GradeDisplay.init(rawValue:)) ?? .percentages }

    var pamoja: Bool { takesPamoja ?? true }

    /// Background syncs wait while running low on battery, if asked to.
    func shouldPauseSync(onBattery: Bool, percent: Int?, lowPower: Bool) -> Bool {
        pausesSyncWhenLow == true && onBattery && (lowPower || (percent ?? 100) <= 20)
    }

    // Compact mode hides the extras without forgetting what was chosen.
    var levels: Bool { showsLevels && !isCompact }
    var countdown: Bool { showsCountdown && !isCompact }
    var weather: Bool { showsWeather && !isCompact }
    var energy: Bool { showsEnergy && !isCompact }
    var music: Bool { showsMusic && !isCompact }
    var bluetooth: Bool { showsBluetooth && !isCompact }

    static func load(from defaults: UserDefaults = .standard) -> ExtraPreferences {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(ExtraPreferences.self, from: data) else { return ExtraPreferences() }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// HL or SL, and the short tag and week a course or heading goes by.
nonisolated enum CourseLabel {
    static func level(_ course: String?) -> String? {
        course?.firstMatch(of: /\b(HL|SL)\b/).map { String($0.1) }
    }

    /// `ESS HL`, `Film SL`: the course code when it is short, else the subject and level.
    static func short(name: String, code: String?) -> String {
        if let code, !code.isEmpty, code.count <= 12, level(code) != nil { return code }
        let subject = CourseEvent.split("[\(name)] x").subject ?? name
        return [subject, level(name)].compactMap(\.self).joined(separator: " ")
    }

    /// `Week 14` from `Week 14 ( 16 Dec — 22 Dec )`.
    static func week(_ heading: String) -> String {
        String(heading.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces)
    }
}

/// The nearest mock, exam or core deadline.
nonisolated struct Countdown: Equatable, Sendable {
    var title: String
    var due: Date

    static func next(events: [CourseEvent], milestones: [Milestone], now: Date) -> Countdown? {
        let exams = events.filter { event in
            event.kind == .deadline && (event.isMajor || CoreKind.of(event.title) != nil)
        }
        .map { Countdown(title: $0.title, due: $0.due) }
        let own = milestones.filter { !$0.isDone }.map { Countdown(title: $0.title, due: $0.due) }
        return (exams + own).filter { $0.due >= now }.min { $0.due < $1.due }
    }

    func days(from now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
    }
}
#endif
