#if os(macOS)
import Foundation
import Observation

/// One graded assessment.
nonisolated struct GradeEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var course: String
    var title: String
    var score: Double?
    var possible: Double?
    /// Canvas's own text for the mark: "85%", "B+", "complete".
    var grade: String?
    var date: Date?
    var url: URL?
    /// Nil for Canvas grades. ManageBac has no grades feed, so those are typed in.
    var isManageBac: Bool?
    /// How much it counts towards its class. Nil means 1.
    var weight: Double?
    /// The IB grade of 1 to 7 a teacher gave this task, where there is one.
    var ibGrade: Int?
    /// A TOK letter grade, A to E.
    var letter: String?

    /// Rows that summarise rather than grade, such as "Overall Task Completion". They never count towards an average.
    var isSummaryRow: Bool { Self.isSummary(title) }

    static func isSummary(_ title: String) -> Bool {
        title.firstMatch(of: /(?i)^\s*overall\b|\b(task|assignment|homework) completion\b|\bcompletion (rate|percentage)\b|^\s*(summary|total|average)\s*$/) != nil
    }

    var weightValue: Double { weight.flatMap { $0 > 0 ? $0 : nil } ?? 1 }

    /// The mark as a percentage. Nil for letters, pass or fail, and anything with no points to divide by.
    var percent: Double? {
        if let score, let possible, possible > 0 { return score / possible * 100 }
        guard let text = grade?.trimmingCharacters(in: .whitespaces), text.hasSuffix("%"),
              let value = Double(text.dropLast().trimmingCharacters(in: .whitespaces)) else { return nil }
        return value
    }

    /// "18/20", or Canvas's own wording when there are no points.
    var display: String {
        if let letter, score == nil { return letter }
        if let score, let possible, possible > 0 {
            let points = "\(score.formatted(.number.precision(.fractionLength(0...1))))/\(possible.formatted(.number.precision(.fractionLength(0...1))))"
            // A task with both shows the teacher's grade first.
            if let letter { return "\(letter) · \(points)" }
            if let ibGrade, possible != 7 { return "\(ibGrade)/7 · \(points)" }
            return points
        }
        return grade ?? score.map { $0.formatted() } ?? "–"
    }
}

/// A class with its marks and their average.
nonisolated struct ClassGrades: Identifiable, Equatable, Sendable {
    var course: String
    var entries: [GradeEntry]
    /// The mean percentage, weighted.
    var average: Double?
    var id: String { course }
}

/// Where each IB grade starts, as a percentage, for grades 1 to 7.
nonisolated struct GradeBoundaries: Codable, Equatable, Sendable {
    /// Seven cutoffs, lowest first. The first is always 0.
    var cutoffs: [Double]

    /// A cautious spread, so a class averaging in the low 90s is a 6 and a 7 has to be earned.
    /// Schools and subjects differ, so each class can set its own.
    static let ibDefault = GradeBoundaries(cutoffs: [0, 25, 40, 55, 68, 82, 95])

    /// Nil unless there are seven cutoffs, from zero, never falling.
    init?(valid cutoffs: [Double]) {
        guard cutoffs.count == 7, cutoffs.first == 0, zip(cutoffs, cutoffs.dropFirst()).allSatisfy({ $0 <= $1 }),
              cutoffs.allSatisfy({ (0...100).contains($0) }) else { return nil }
        self.cutoffs = cutoffs
    }

    init(cutoffs: [Double]) { self.cutoffs = cutoffs }

    func grade(forPercent percent: Double) -> Int {
        (cutoffs.lastIndex { percent >= $0 } ?? 0) + 1
    }

    /// Reads a Canvas grading scheme whose names are the grades 1 to 7. Letter schemes cannot be mapped, so nil.
    static func fromCanvasScheme(_ scheme: [(name: String, value: Double)]) -> GradeBoundaries? {
        var cutoffs = [Double](repeating: -1, count: 7)
        for item in scheme {
            guard let grade = Int(item.name.trimmingCharacters(in: .whitespaces)), (1...7).contains(grade) else { return nil }
            cutoffs[grade - 1] = item.value * 100
        }
        guard !cutoffs.contains(-1) else { return nil }
        cutoffs[0] = 0
        return GradeBoundaries(valid: cutoffs)
    }
}

/// Grade-7 marks that third-party sites reported for May 2025, as a percentage of the total mark, plus a harder margin.
///
/// The IB gives exact boundaries only to schools, and they change every session, subject, level and time zone.
/// Each figure is the middle of a reported range (German HL is the May 2024 IB sheet, as no 2025 figure was found),
/// so treat it as a rough guide. The student asked for most grade-7 marks to be 13 percentage points higher, to
/// aim above the usual standard. Physics, Biology and Chemistry stay at the reported marks, and ESS HL is the
/// student's own 85%. Other grades are estimated by scaling the general default, which is not IB data.
/// Anything the student sets wins.
nonisolated enum IBBoundaryTable {
    struct Match: Equatable, Sendable {
        var boundaries: GradeBoundaries
        var note: String
    }

    /// Added to a reported grade-7 mark, unless the subject opts out.
    static let harderBy = 13.0

    private enum Level: String { case hl = "HL", sl = "SL" }

    /// Name, how the class is recognised, level, grade-7 percentage, and the margin added to it.
    private static let sevens: [(subject: String, pattern: Regex<Substring>, level: Level, reported: Double, margin: Double)] = [
        ("Physics", /physics/, .hl, 69, 0), ("Physics", /physics/, .sl, 64, 0),
        ("Maths AA", /maths aa/, .hl, 74, 13), ("Maths AA", /maths aa/, .sl, 71, 13),
        ("Maths AI", /maths ai/, .hl, 72, 13), ("Maths AI", /maths ai/, .sl, 72, 13),
        ("Biology", /biology/, .hl, 76, 0), ("Biology", /biology/, .sl, 75, 0),
        ("Chemistry", /chemistry/, .hl, 75, 0), ("Chemistry", /chemistry/, .sl, 71, 0),
        ("Economics", /economics/, .hl, 77, 13), ("Economics", /economics/, .sl, 76, 13),
        ("Business", /business/, .hl, 73, 13), ("Business", /business/, .sl, 77, 13),
        ("Film", /\bfilm\b/, .hl, 84, 13), ("Film", /\bfilm\b/, .sl, 82, 13),
        ("ESS", /\bess\b|environmental systems/, .hl, 85, 0), ("ESS", /\bess\b|environmental systems/, .sl, 67, 13),
        ("German B", /german/, .hl, 86, 13), ("German B", /german/, .sl, 81, 13),
    ]

    /// Nil when the class has no HL or SL in its name, or no figure is known for its subject.
    static func match(forCourse label: String) -> Match? {
        let text = label.lowercased()
            .replacing(/analysis( and approaches)?|mathematics aa|math aa|maths? \(?aa\)?/, with: "maths aa")
            .replacing(/applications( and interpretation)?|mathematics ai|math ai|maths? \(?ai\)?/, with: "maths ai")
        guard let level = text.firstMatch(of: /\b(hl|sl)\b/).flatMap({ Level(rawValue: String($0.1).uppercased()) }),
              let row = sevens.first(where: { $0.level == level && text.firstMatch(of: $0.pattern) != nil }) else { return nil }
        let seven = min(100, row.reported + row.margin)
        let scale = seven / GradeBoundaries.ibDefault.cutoffs[6]
        var cutoffs = GradeBoundaries.ibDefault.cutoffs.map { min(100, ($0 * scale).rounded()) }
        cutoffs[0] = 0
        cutoffs[6] = seven
        guard let boundaries = GradeBoundaries(valid: cutoffs) else { return nil }
        return Match(boundaries: boundaries, note: row.margin > 0
            ? "Estimated: the reported grade-7 mark for \(row.subject) \(level.rawValue) (about \(Int(row.reported))%) plus \(Int(row.margin)) points, so \(Int(seven))% for a 7."
            : "Estimated: \(Int(seven))% for a 7 in \(row.subject) \(level.rawValue), as reported or set by you. Other grades are scaled from it.")
    }
}

/// One class on the IB scale.
nonisolated struct IBMean: Equatable, Sendable {
    var mean: Double
    /// False when the mean came from percentages through the boundaries.
    var usesIBGrades: Bool
}

nonisolated struct IBClass: Identifiable, Equatable, Sendable {
    var course: String
    var percent: Double?
    /// The class's mean on the 1 to 7 scale.
    var mean: Double
    var usesIBGrades: Bool
    /// The mean as a whole grade.
    var grade: Int { min(7, max(1, Int(mean.rounded()))) }
    var id: String { course }
}

nonisolated struct IBSummary: Equatable, Sendable {
    var classes: [IBClass]
    /// The mean of the classes' 1 to 7 grades.
    var average: Double?
    /// Their mean percentage.
    var percent: Double?
}

nonisolated enum GradeMath {
    /// The mean of the percentages. Ungraded and non-numeric entries are left out; nil if none count.
    static func average(_ entries: [GradeEntry]) -> Double? {
        let marks = entries.filter { !$0.isSummaryRow }.compactMap { entry in entry.percent.flatMap { $0.isFinite ? ($0, entry.weightValue) : nil } }
        let total = marks.reduce(0) { $0 + $1.1 }
        return total > 0 ? marks.reduce(0) { $0 + $1.0 * $1.1 } / total : nil
    }

    /// A class's mean on the 1 to 7 scale. Teacher-given IB grades are averaged as they are (6, 5, 5, 5 is 5.25).
    /// Only marks that have no IB grade, just points or percentages, go through the boundaries. Nil if nothing counts.
    static func ibMean(_ entries: [GradeEntry], boundaries: GradeBoundaries) -> IBMean? {
        let entries = entries.filter { !$0.isSummaryRow }
        let given = entries.filter { $0.ibGrade != nil }
        if given.isEmpty {
            guard let percent = average(entries) else { return nil }
            return IBMean(mean: Double(boundaries.grade(forPercent: percent)), usesIBGrades: false)
        }
        var values: [(value: Double, weight: Double)] = given.map { (Double($0.ibGrade ?? 0), $0.weightValue) }
        for entry in entries where entry.ibGrade == nil {
            if let percent = entry.percent, percent.isFinite { values.append((Double(boundaries.grade(forPercent: percent)), entry.weightValue)) }
        }
        let total = values.reduce(0) { $0 + $1.weight }
        return IBMean(mean: values.reduce(0) { $0 + $1.value * $1.weight } / total, usesIBGrades: true)
    }

    /// Each class on the 1 to 7 scale. Classes with nothing graded are left out.
    static func ib(_ entries: [GradeEntry], boundaries: (String) -> GradeBoundaries) -> IBSummary {
        // TOK has letter grades, so it stays out of the numeric 1 to 7 average.
        let classes = classes(entries).compactMap { group -> IBClass? in
            guard !isTOK(group.course), let result = ibMean(group.entries, boundaries: boundaries(group.course)) else { return nil }
            return IBClass(course: group.course, percent: group.average, mean: result.mean, usesIBGrades: result.usesIBGrades)
        }
        guard !classes.isEmpty else { return IBSummary(classes: [], average: nil, percent: nil) }
        let percents = classes.compactMap(\.percent)
        return IBSummary(
            classes: classes,
            average: Double(classes.map(\.grade).reduce(0, +)) / Double(classes.count),
            percent: percents.isEmpty ? nil : percents.reduce(0, +) / Double(percents.count)
        )
    }

    /// Theory of Knowledge is graded A to E, not 1 to 7.
    static func isTOK(_ course: String) -> Bool {
        course.firstMatch(of: /(?i)\btok\b|theory of knowledge/) != nil
    }

    /// A to E as 5 down to 1, averaged. Nil if there are no letters.
    static func tokLetter(_ entries: [GradeEntry]) -> (mean: Double, letter: String)? {
        let values = entries.filter { !$0.isSummaryRow }.compactMap { entry -> Double? in
            entry.letter.flatMap { "EDCBA".firstIndex(of: Character($0.uppercased())) }.map { Double("EDCBA".distance(from: "EDCBA".startIndex, to: $0) + 1) }
        }
        guard !values.isEmpty else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let letters = Array("EDCBA")
        return (mean, String(letters[min(4, max(0, Int(mean.rounded()) - 1))]))
    }

    static func classes(_ entries: [GradeEntry]) -> [ClassGrades] {
        Dictionary(grouping: entries.filter { !$0.isSummaryRow }, by: \.course)
            .map { course, items in
                ClassGrades(
                    course: course,
                    entries: items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) },
                    average: average(items)
                )
            }
            .sorted { $0.course.localizedStandardCompare($1.course) == .orderedAscending }
    }
}

nonisolated enum GradesError: LocalizedError, Equatable {
    case unauthorized, busy, other(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: "Canvas rejected the token, so grades are not updating."
        case .busy: "Canvas is limiting requests. Grades will refresh later."
        case .other(let text): text
        }
    }
}

/// Grades read from Canvas, kept on disk so they show at once and survive a failed refresh.
@Observable
final class GradesStore {
    /// Where grades are fetched from. Nil when there is no address or token.
    typealias Source = () async -> (base: URL, token: String)?
    typealias Fetch = (_ base: URL, _ token: String) async throws -> Fetched

    /// What one Canvas read brings back.
    struct Fetched: Sendable {
        var entries: [GradeEntry]
        /// Boundaries Canvas itself publishes, by class.
        var scales: [String: GradeBoundaries] = [:]
    }

    nonisolated static let refreshInterval: Duration = .seconds(3600)
    /// A sync this recent makes another one unnecessary.
    nonisolated static let recent: TimeInterval = 5 * 60

    /// Pamoja grades from Canvas.
    private(set) var entries: [GradeEntry] = []
    /// ManageBac grades the student typed in.
    private(set) var manual: [GradeEntry] = []
    private(set) var manageBacSyncedAt: Date?
    /// How the last ManageBac read went, shown beside the grades.
    private(set) var manageBacMessage: String?
    private(set) var canvasScales: [String: GradeBoundaries] = [:]
    /// Boundaries the student set, which win over everything else.
    private(set) var custom: [String: GradeBoundaries] = [:]
    private(set) var lastSyncedAt: Date?
    private(set) var isSyncing = false
    private(set) var message: String?

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let source: Source
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Called when Canvas refuses the token.
    @ObservationIgnored var onUnauthorized: () -> Void = {}

    private struct Saved: Codable {
        var entries: [GradeEntry]
        var lastSyncedAt: Date?
        var manual: [GradeEntry]?
        var manageBacSyncedAt: Date?
        var canvasScales: [String: GradeBoundaries]?
        var custom: [String: GradeBoundaries]?
    }

    /// Everything graded, whichever system it came from.
    var allEntries: [GradeEntry] { entries + manual }

    init(file: URL? = GradesStore.defaultFile, source: @escaping Source, fetch: @escaping Fetch) {
        self.file = file
        self.source = source
        self.fetch = fetch
        // The cache is a small local file, so the screen has grades before any network call.
        if let file, let data = try? Data(contentsOf: file), let saved = try? Self.decoder.decode(Saved.self, from: data) {
            entries = saved.entries
            lastSyncedAt = saved.lastSyncedAt
            manual = saved.manual ?? []
            manageBacSyncedAt = saved.manageBacSyncedAt
            // Rows read by earlier versions came from a chart that mislabelled tasks as classes, so they are dropped.
            manual.removeAll { $0.id.hasPrefix("mb-") }
            // Summary rows read by earlier versions, such as "Overall Task Completion", are dropped too.
            manual.removeAll { $0.isSummaryRow }
            entries.removeAll { $0.isSummaryRow }
            canvasScales = saved.canvasScales ?? [:]
            custom = saved.custom ?? [:]
        }
    }

    // MARK: Averages

    var overallAverage: Double? { GradeMath.average(allEntries) }
    var classes: [ClassGrades] { GradeMath.classes(allEntries) }
    var manageBacClasses: [ClassGrades] { GradeMath.classes(manual) }
    var canvasClasses: [ClassGrades] { GradeMath.classes(entries) }
    var ibSummary: IBSummary { GradeMath.ib(allEntries, boundaries: boundaries(for:)) }

    /// The student's own boundaries, else the school's, else the reported ones for the subject and level, else a general default.
    func boundaries(for course: String) -> GradeBoundaries {
        custom[course] ?? canvasScales[course] ?? IBBoundaryTable.match(forCourse: course)?.boundaries ?? .ibDefault
    }

    /// Where a class's boundaries come from, in words.
    func boundarySource(for course: String) -> String {
        if custom[course] != nil { return "Your own boundaries." }
        if canvasScales[course] != nil { return "The scale your school publishes in Pamoja." }
        return IBBoundaryTable.match(forCourse: course)?.note
            ?? "General default. Name the class with HL or SL, such as \"Physics HL\", for subject figures, or set your own."
    }
    /// A class's 1 to 7 result: its mean, as a whole grade, and whether it came from the teacher's own grades.
    func ibResult(for group: ClassGrades) -> (mean: Double, grade: Int, usesIBGrades: Bool)? {
        GradeMath.ibMean(group.entries, boundaries: boundaries(for: group.course)).map {
            ($0.mean, min(7, max(1, Int($0.mean.rounded()))), $0.usesIBGrades)
        }
    }

    func usesCustomBoundaries(_ course: String) -> Bool { custom[course] != nil }

    func setBoundaries(_ boundaries: GradeBoundaries?, for course: String) {
        custom[course] = boundaries
        save()
    }

    func addManual(course: String, title: String, score: Double, possible: Double, weight: Double?) {
        guard possible > 0, score >= 0, !course.isEmpty, !title.isEmpty else { return }
        manual.append(GradeEntry(
            id: "manual-\(UUID().uuidString)", course: course, title: title, score: score, possible: possible,
            date: .now, isManageBac: true, weight: weight
        ))
        save()
    }

    /// Takes what a ManageBac page showed. A class read again replaces its earlier read; others stay.
    func importManageBac(_ outcome: ManageBacScrape.Outcome) {
        switch outcome {
        case .loginNeeded:
            manageBacMessage = "ManageBac asked you to sign in. Sign in in the window, then open your grades page."
        case .noRows(let reason):
            manageBacMessage = "\(reason) Your saved grades are unchanged."
        case .entries(let all):
            let scraped = all.filter { !$0.isSummaryRow }
            guard !scraped.isEmpty else {
                manageBacMessage = "Only summary rows were found on this page. Your saved grades are unchanged."
                return
            }
            let courses = Set(scraped.map(\.course))
            manual.removeAll { $0.id.hasPrefix("mb2-") && courses.contains($0.course) }
            manual += scraped
            manageBacSyncedAt = .now
            let graded = scraped.filter { $0.percent != nil }.count
            let ungraded = scraped.count - graded
            manageBacMessage = "Read \(scraped.count) \(scraped.count == 1 ? "item" : "items") for \(courses.count) \(courses.count == 1 ? "class" : "classes")"
                + (ungraded > 0 ? ": \(graded) graded, \(ungraded) not graded yet (left out of averages)." : ".")
            save()
        }
    }

    func noteManageBac(_ text: String) { manageBacMessage = text }

    func removeManual(_ id: String) {
        manual.removeAll { $0.id == id }
        save()
    }

    var hasAnyGrades: Bool { !entries.isEmpty || !manual.isEmpty }

    /// Marks from the last week, for the compact bubble.
    func recentCount(now: Date = .now) -> Int {
        allEntries.count { ($0.date ?? .distantPast) > now.addingTimeInterval(-7 * 24 * 3600) }
    }

    // MARK: Syncing

    /// Syncs once at launch and then every hour while the app runs.
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.syncIfDue()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.refreshInterval)
                await self?.syncIfDue()
            }
        }
    }

    /// Skipped when one ran a moment ago, so opening the HUD or the loop never doubles up.
    func syncIfDue(now: Date = .now) async {
        if let last = [lastAttempt, lastSyncedAt].compactMap(\.self).max(), now.timeIntervalSince(last) < Self.recent { return }
        await sync(now: now)
    }

    /// The refresh button. It still waits for a sync already under way.
    func refresh() async { await sync(now: .now) }

    private func sync(now: Date) async {
        guard !isSyncing, let (base, token) = await source() else { return }
        isSyncing = true
        lastAttempt = now
        defer { isSyncing = false }
        do {
            let fetched = try await fetch(base, token)
            entries = fetched.entries
            canvasScales = fetched.scales
            lastSyncedAt = Date.now
            message = nil
            save()
        } catch {
            // Whatever is saved stays on screen.
            if let error = error as? GradesError, error == .unauthorized { onUnauthorized() }
            message = (error as? LocalizedError)?.errorDescription ?? "Grades could not be refreshed. The last saved ones are shown."
        }
    }

    /// Forgets the Canvas grades. Typed-in ManageBac ones and the student's boundaries stay.
    func clear() {
        entries = []
        canvasScales = [:]
        lastSyncedAt = nil
        message = nil
        lastAttempt = nil
        save()
    }

    private func save() {
        guard let file, let data = try? Self.encoder.encode(Saved(entries: entries, lastSyncedAt: lastSyncedAt, manual: manual, manageBacSyncedAt: manageBacSyncedAt, canvasScales: canvasScales, custom: custom)) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    nonisolated static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "PulseHUD/grades.json")
    }

    private nonisolated static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
#endif
