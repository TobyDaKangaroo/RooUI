#if os(macOS)
import Foundation
import Observation

nonisolated enum VaultKind: String, Codable, Sendable, CaseIterable {
    case flashcards, exams, notes
}

nonisolated struct Flashcard: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var front: String
    var back: String
    var due = Date.now
    /// Leitner box: a right answer moves it up and away, a wrong one back to the start.
    var box = 0

    static let gaps: [TimeInterval] = [0, 1, 3, 7, 16].map { $0 * 86_400 }

    func answered(correctly: Bool, now: Date = .now) -> Flashcard {
        var card = self
        card.box = correctly ? min(box + 1, Self.gaps.count - 1) : 0
        card.due = correctly ? now.addingTimeInterval(Self.gaps[card.box]) : now.addingTimeInterval(10 * 60)
        return card
    }
}

nonisolated struct Deck: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var subject: String
    var title: String
    var created = Date.now
    var cards: [Flashcard]
}

/// A line of the vault's `index.json`: enough to draw the Home screen without opening a single deck.
nonisolated struct VaultEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var subject: String
    var kind: VaultKind
    var title: String
    var created: Date
    /// Path from the vault folder.
    var file: String
    var cardCount = 0
    var dueDates: [Date] = []
    /// The latest exam score, in percent.
    var score: Double?

    func dueCount(now: Date = .now) -> Int { dueDates.count { $0 <= now } }
}

/// `StudyVault/<Subject>/{flashcards,exams,notes}/`, with `index.json` as a cache.
/// Every provider, Terminal and clipboard imports write here, and only here.
actor StudyVault {
    nonisolated static var defaultRoot: URL {
        URL(filePath: ClaudeCode.realHome).appending(path: "Library/Application Support/PulseHUD/StudyVault", directoryHint: .isDirectory)
    }

    nonisolated let root: URL
    private var cache: [VaultEntry]?

    init(root: URL = StudyVault.defaultRoot) {
        self.root = root
    }

    /// Where Terminal hand-offs happen, away from the subject folders.
    nonisolated var inbox: URL { root.appending(path: "_inbox", directoryHint: .isDirectory) }

    nonisolated static func folderName(_ subject: String) -> String {
        let cleaned = subject
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return cleaned.isEmpty ? "General" : String(cleaned.prefix(80))
    }

    private nonisolated static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func folder(_ subject: String, _ kind: VaultKind) throws -> URL {
        let url = root.appending(path: Self.folderName(subject), directoryHint: .isDirectory)
            .appending(path: kind.rawValue, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func relative(_ url: URL) -> String {
        // Enumerating a folder can return the real path of a symlinked one, such as /var and /private/var.
        let base = root.resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : url.lastPathComponent
    }

    // MARK: Index

    func entries() -> [VaultEntry] {
        if let cache { return cache }
        let indexURL = root.appending(path: "index.json")
        if let data = try? Data(contentsOf: indexURL), let saved = try? Self.decoder.decode(Index.self, from: data) {
            cache = saved.entries
            return saved.entries
        }
        return rebuildIndex()
    }

    private struct Index: Codable { var version = 1; var entries: [VaultEntry] }

    private func store(_ entries: [VaultEntry]) {
        cache = entries
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? Self.encoder.encode(Index(entries: entries)) {
            try? data.write(to: root.appending(path: "index.json"), options: .atomic)
        }
    }

    private func upsert(_ entry: VaultEntry) {
        var all = entries().filter { $0.id != entry.id }
        all.append(entry)
        store(all.sorted { $0.created > $1.created })
    }

    /// Reads every subject folder again. Used when the index is missing, or when files were added by hand.
    @discardableResult
    func rebuildIndex() -> [VaultEntry] {
        let files = FileManager.default
        var found: [VaultEntry] = []
        let subjects = (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for folder in subjects where !folder.lastPathComponent.hasPrefix("_") && !folder.lastPathComponent.hasPrefix(".") {
            let subject = folder.lastPathComponent
            for file in (try? files.contentsOfDirectory(at: folder.appending(path: "flashcards"), includingPropertiesForKeys: nil)) ?? []
            where file.pathExtension == "json" {
                if let data = try? Data(contentsOf: file), let deck = try? Self.decoder.decode(Deck.self, from: data) {
                    found.append(Self.entry(for: deck, file: relative(file)))
                }
            }
            for file in (try? files.contentsOfDirectory(at: folder.appending(path: "exams"), includingPropertiesForKeys: nil)) ?? []
            where file.lastPathComponent.hasSuffix(".exam.json") {
                if let data = try? Data(contentsOf: file), let exam = try? Self.decoder.decode(PracticeExam.self, from: data) {
                    let result = result(forExam: exam.id, subject: subject)
                    found.append(Self.entry(for: exam, file: relative(file.deletingLastPathComponent().appending(path: "\(exam.id).html")), score: result?.percent))
                }
            }
            for file in (try? files.contentsOfDirectory(at: folder.appending(path: "notes"), includingPropertiesForKeys: [.creationDateKey])) ?? []
            where file.pathExtension == "md" {
                let created = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
                found.append(VaultEntry(id: "note-\(file.deletingPathExtension().lastPathComponent)", subject: subject, kind: .notes,
                                        title: file.deletingPathExtension().lastPathComponent, created: created, file: relative(file)))
            }
        }
        store(found.sorted { $0.created > $1.created })
        return cache ?? []
    }

    private nonisolated static func entry(for deck: Deck, file: String) -> VaultEntry {
        VaultEntry(id: deck.id, subject: deck.subject, kind: .flashcards, title: deck.title, created: deck.created, file: file,
                   cardCount: deck.cards.count, dueDates: deck.cards.map(\.due).sorted())
    }

    private nonisolated static func entry(for exam: PracticeExam, file: String, score: Double?) -> VaultEntry {
        VaultEntry(id: exam.id, subject: exam.subject, kind: .exams, title: exam.title, created: exam.created, file: file, score: score)
    }

    // MARK: Decks

    @discardableResult
    func save(_ deck: Deck) throws -> VaultEntry {
        let url = try folder(deck.subject, .flashcards).appending(path: "\(deck.id).json")
        try Self.encoder.encode(deck).write(to: url, options: .atomic)
        let entry = Self.entry(for: deck, file: relative(url))
        upsert(entry)
        return entry
    }

    func deck(_ id: String) -> Deck? {
        guard let entry = entries().first(where: { $0.id == id && $0.kind == .flashcards }),
              let data = try? Data(contentsOf: root.appending(path: entry.file)) else { return nil }
        return try? Self.decoder.decode(Deck.self, from: data)
    }

    // MARK: Exams

    @discardableResult
    func save(_ exam: PracticeExam, html: String) throws -> VaultEntry {
        let folder = try folder(exam.subject, .exams)
        try Self.encoder.encode(exam).write(to: folder.appending(path: "\(exam.id).exam.json"), options: .atomic)
        let page = folder.appending(path: "\(exam.id).html")
        try html.write(to: page, atomically: true, encoding: .utf8)
        let entry = Self.entry(for: exam, file: relative(page), score: nil)
        upsert(entry)
        return entry
    }

    func exam(_ id: String) -> (exam: PracticeExam, html: String, url: URL)? {
        guard let entry = entries().first(where: { $0.id == id && $0.kind == .exams }) else { return nil }
        let page = root.appending(path: entry.file)
        let json = page.deletingLastPathComponent().appending(path: "\(id).exam.json")
        guard let data = try? Data(contentsOf: json), let exam = try? Self.decoder.decode(PracticeExam.self, from: data),
              let html = try? String(contentsOf: page, encoding: .utf8) else { return nil }
        return (exam, html, page)
    }

    func save(_ result: ExamResult, for exam: PracticeExam) throws {
        let url = try folder(exam.subject, .exams).appending(path: "\(exam.id).result.json")
        try Self.encoder.encode(result).write(to: url, options: .atomic)
        if var entry = entries().first(where: { $0.id == exam.id }) {
            entry.score = result.percent
            upsert(entry)
        }
    }

    func result(forExam id: String, subject: String) -> ExamResult? {
        let url = root.appending(path: Self.folderName(subject)).appending(path: "exams/\(id).result.json")
        return (try? Data(contentsOf: url)).flatMap { try? Self.decoder.decode(ExamResult.self, from: $0) }
    }

    // MARK: Notes

    @discardableResult
    func saveNote(subject: String, title: String, body: String) throws -> VaultEntry {
        let name = Self.folderName(title.isEmpty ? "Note" : title)
        let url = try folder(subject, .notes).appending(path: "\(name).md")
        try body.write(to: url, atomically: true, encoding: .utf8)
        let entry = VaultEntry(id: "note-\(name)", subject: Self.folderName(subject), kind: .notes, title: name, created: .now, file: relative(url))
        upsert(entry)
        return entry
    }

    // MARK: Clipboard and files from elsewhere

    enum Imported: Sendable { case deck(VaultEntry), exam(VaultEntry), note(VaultEntry) }

    /// Anything a provider, Terminal or the clipboard produced ends up in the same folders.
    func importText(_ text: String, subject: String, topic: String) throws -> Imported {
        if let exam = AIJSON.exam(from: text, subject: subject, fallbackPaper: "Paper 1") {
            return .exam(try save(exam, html: ExamHTML.render(exam)))
        }
        if let parsed = AIJSON.deck(from: text) {
            let deck = Deck(subject: subject, title: parsed.title ?? (topic.isEmpty ? "\(subject) flashcards" : topic), cards: parsed.cards)
            return .deck(try save(deck))
        }
        return .note(try saveNote(subject: subject, title: topic.isEmpty ? "Imported \(Date.now.formatted(date: .numeric, time: .shortened))" : topic, body: text))
    }

    func subjects() -> [String] {
        Array(Set(entries().map(\.subject))).sorted()
    }
}

/// The vault as the interface sees it: cached lists, updated after each change.
@Observable
final class VaultModel {
    private(set) var entries: [VaultEntry] = []
    /// Decks with cards due, most due first.
    private(set) var dueDecks: [VaultEntry] = []
    private(set) var dueTotal = 0
    private(set) var recentExams: [VaultEntry] = []
    private(set) var hasLoaded = false

    @ObservationIgnored let store = StudyVault()

    func load() async {
        apply(await store.entries())
    }

    func rebuild() async {
        apply(await store.rebuildIndex())
    }

    func apply(_ all: [VaultEntry]) {
        let now = Date.now
        entries = all
        dueDecks = all.filter { $0.kind == .flashcards && $0.dueCount(now: now) > 0 }
            .sorted { $0.dueCount(now: now) > $1.dueCount(now: now) }
        dueTotal = dueDecks.reduce(0) { $0 + $1.dueCount(now: now) }
        recentExams = Array(all.filter { $0.kind == .exams }.prefix(4))
        hasLoaded = true
    }

    func entry(_ id: String) -> VaultEntry? { entries.first { $0.id == id } }

    func save(_ deck: Deck) async throws {
        try await store.save(deck)
        await load()
    }

    func importText(_ text: String, subject: String, topic: String) async throws -> StudyVault.Imported {
        let result = try await store.importText(text, subject: subject, topic: topic)
        await load()
        return result
    }
}
#endif
