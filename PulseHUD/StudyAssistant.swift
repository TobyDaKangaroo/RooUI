#if os(macOS)
import AppKit
import Observation

/// Everything the AI features share: the provider settings, Ollama, the vault, and the jobs that fill it.
/// Requests, file writes and parsing run off the main actor; this class only holds what the interface shows.
@Observable
final class StudyAssistant {
    struct Request: Equatable {
        var subject: String
        var topic: String
    }

    let config = AIConfig()
    let ollama = OllamaSetup()
    let vault = VaultModel()

    /// Set while the "generate" card is open.
    var request: Request?
    var reviewDeck: Deck?
    private(set) var isWorking = false
    private(set) var progress = ""
    var notice: String?
    /// Lets the HUD get out of the way when a window opens.
    @ObservationIgnored var onOpenWindow: () -> Void = {}
    @ObservationIgnored private var windows: [String: ExamWindowController] = [:]
    @ObservationIgnored private var job: Task<Void, Never>?

    func client() -> AIClient {
        AIClient(settings: config.settings())
    }

    func start() async {
        await vault.load()
        await ollama.check()
        // Fill in the model Ollama would pull, so the field is never empty.
        if config.ollamaModel.isEmpty { config.ollamaModel = ollama.recommended }
    }

    // MARK: Generating

    func openGenerator(subject: String = "", topic: String = "") {
        notice = nil
        request = Request(subject: subject, topic: topic)
    }

    func cancel() {
        job?.cancel()
        isWorking = false
        progress = ""
    }

    private func run(_ label: String, _ work: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        notice = nil
        progress = label
        job = Task { [weak self] in
            guard let self else { return }
            do {
                try await work()
            } catch is CancellationError {
                notice = "Cancelled."
            } catch {
                notice = error.localizedDescription
            }
            isWorking = false
            progress = ""
        }
    }

    private func providerName(_ client: AIClient) async -> String {
        let kind = await client.resolve()
        return kind == .auto ? "your assistant" : kind.title
    }

    func generateExam(subject: String, topic: String, style: PaperStyle, count: Int) {
        let subject = subject.trimmingCharacters(in: .whitespaces).isEmpty ? "General" : subject.trimmingCharacters(in: .whitespaces)
        run("Asking the assistant to write the exam…") { [self] in
            let client = client()
            progress = "Asking \(await providerName(client)) to write the exam…"
            let reply = try await client.complete(system: ExamPrompts.system, prompt: ExamPrompts.exam(subject: subject, topic: topic, style: style, count: count))
            guard let exam = AIJSON.exam(from: reply, subject: subject, fallbackPaper: style.rawValue) else {
                throw AIError.badResponse("The reply was not a usable exam. Try again, or choose another provider.")
            }
            let entry = try await vault.store.save(exam, html: ExamHTML.render(exam))
            await vault.load()
            request = nil
            await openExam(entry.id)
        }
    }

    func generateDeck(subject: String, topic: String, count: Int) {
        let subject = subject.trimmingCharacters(in: .whitespaces).isEmpty ? "General" : subject.trimmingCharacters(in: .whitespaces)
        run("Asking the assistant for flashcards…") { [self] in
            let client = client()
            progress = "Asking \(await providerName(client)) for flashcards…"
            let reply = try await client.complete(system: ExamPrompts.system, prompt: ExamPrompts.deck(subject: subject, topic: topic, count: count))
            guard let parsed = AIJSON.deck(from: reply) else {
                throw AIError.badResponse("The reply was not usable flashcards. Try again, or choose another provider.")
            }
            let deck = Deck(subject: subject, title: parsed.title ?? (topic.isEmpty ? "\(subject) flashcards" : topic), cards: parsed.cards)
            try await vault.save(deck)
            notice = "Saved \(deck.cards.count) flashcards to \(StudyVault.folderName(subject))/flashcards."
        }
    }

    /// For using a chat window instead: copies the exam prompt, and "Import from Clipboard" takes the answer back.
    func copyPrompt(subject: String, topic: String, style: PaperStyle, count: Int) {
        let text = ExamPrompts.system + "\n\n" + ExamPrompts.exam(subject: subject.isEmpty ? "General" : subject, topic: topic, style: style, count: count)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = "Prompt copied. Paste it into any assistant, copy its reply, then choose Import from Clipboard."
    }

    func importClipboard(subject: String, topic: String) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = "The clipboard has no text."
            return
        }
        let subject = subject.trimmingCharacters(in: .whitespaces).isEmpty ? "General" : subject.trimmingCharacters(in: .whitespaces)
        run("Importing…") { [self] in
            switch try await vault.importText(text, subject: subject, topic: topic) {
            case .exam(let entry):
                request = nil
                await openExam(entry.id)
            case .deck(let entry): notice = "Imported “\(entry.title)”: \(entry.cardCount) flashcards."
            case .note(let entry): notice = "Saved as a note in \(entry.subject)/notes."
            }
        }
    }

    // MARK: Exams

    func openExam(_ id: String) async {
        if let existing = windows[id] {
            existing.show()
            return
        }
        guard let stored = await vault.store.exam(id) else {
            notice = "That exam could not be found in the Study Vault."
            return
        }
        let session = ExamSession(exam: stored.exam, html: stored.html)
        session.previous = await vault.store.result(forExam: id, subject: stored.exam.subject)
        session.onGrade = { [weak self, weak session] json in
            guard let self, let session else { return }
            grade(session, submission: json)
        }
        session.onMistakes = { [weak self, weak session] in
            guard let self, let session else { return }
            makeMistakeDeck(session)
        }
        let controller = ExamWindowController(session: session)
        controller.onClose = { [weak self] in self?.windows[id] = nil }
        windows[id] = controller
        onOpenWindow()
        controller.show()
    }

    private func grade(_ session: ExamSession, submission: String) {
        guard session.phase != .grading else { return }
        struct Submission: Decodable { var answers: [String: String] }
        guard let data = submission.data(using: .utf8), let parsed = try? JSONDecoder().decode(Submission.self, from: data) else {
            session.message = "The answers could not be read."
            return
        }
        session.phase = .grading
        session.message = nil
        let exam = session.exam
        Task { [self] in
            do {
                let client = client()
                let result = try await ExamGrader.grade(exam, answers: parsed.answers) { system, prompt in
                    try await client.complete(system: system, prompt: prompt)
                }
                try? await vault.store.save(result, for: exam)
                await vault.load()
                session.result = result
                session.phase = .graded
            } catch {
                session.phase = .taking
                session.message = error.localizedDescription
            }
        }
    }

    private func makeMistakeDeck(_ session: ExamSession) {
        guard let result = session.result, !session.isMakingCards else { return }
        session.isMakingCards = true
        let exam = session.exam
        Task { [self] in
            do {
                let reply = try await client().complete(system: ExamPrompts.system, prompt: ExamPrompts.mistakes(exam: exam, result: result))
                guard let parsed = AIJSON.deck(from: reply) else { throw AIError.badResponse("The reply was not usable flashcards.") }
                let deck = Deck(subject: exam.subject, title: "Mistakes: \(exam.title)", cards: parsed.cards)
                try await vault.save(deck)
                session.message = "Saved \(deck.cards.count) flashcards to \(StudyVault.folderName(exam.subject))/flashcards."
            } catch {
                session.message = error.localizedDescription
            }
            session.isMakingCards = false
        }
    }

    // MARK: Flashcards

    func startReview(_ entryID: String) {
        Task { [self] in
            guard let deck = await vault.store.deck(entryID) else {
                notice = "That deck could not be found."
                return
            }
            reviewDeck = deck
        }
    }

    /// Called after each answer, so nothing is lost if the card is closed with Esc.
    func saveProgress(_ deck: Deck) {
        Task { try? await vault.save(deck) }
    }

    func finishReview(_ deck: Deck) {
        reviewDeck = nil
        Task { try? await vault.save(deck) }
    }
}
#endif
