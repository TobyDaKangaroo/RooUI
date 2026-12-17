#if os(macOS)
import Foundation

/// One question in a generated exam. The mark scheme stays here and never goes into the HTML file.
nonisolated struct ExamQuestion: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case written, multipleChoice }

    var id: String
    var number: String
    var marks: Int
    var commandTerm: String
    var stimulus: String?
    var prompt: String
    var kind: Kind
    var options: [String]
    var correctOption: Int?
    var markScheme: [String]
}

nonisolated struct PracticeExam: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var subject: String
    var title: String
    var paper: String
    var durationMinutes: Int
    var instructions: String
    var created = Date.now
    var questions: [ExamQuestion]

    var totalMarks: Int { questions.reduce(0) { $0 + $1.marks } }
}

nonisolated enum PaperStyle: String, CaseIterable, Identifiable, Sendable {
    case paper1 = "Paper 1", paper2 = "Paper 2"

    var id: Self { self }

    var brief: String {
        switch self {
        case .paper1: "Paper 1: short-answer and stimulus-based questions. Use multiple-choice for some questions where the subject suits it."
        case .paper2: "Paper 2: structured and extended-response questions, building from short parts to a longer written answer."
        }
    }
}

// MARK: - Asking the assistant

nonisolated enum ExamPrompts {
    static let system = """
        You write practice material for IB Diploma students. Reply with one JSON object and nothing else: \
        no commentary and no code fences.
        """

    static func exam(subject: String, topic: String, style: PaperStyle, count: Int) -> String {
        """
        Write an IB Diploma practice exam for \(subject). Topic or task: \(topic.isEmpty ? "the whole course" : topic).
        \(style.brief)
        Write \(count) questions in the style of the real IB papers. Use IB command terms (define, describe, explain, \
        analyse, evaluate, discuss, compare, to what extent). Give a short stimulus (a data table, quotation, source or \
        scenario, as plain text) to the questions that suit one. Give every question a mark scheme as a list of separate \
        creditable points.

        Reply with this JSON and nothing else:
        {"title": "...", "paper": "\(style.rawValue)", "durationMinutes": 45, "instructions": "...",
         "questions": [
           {"number": "1", "marks": 4, "commandTerm": "Explain", "stimulus": "text or null", "kind": "written",
            "prompt": "...", "options": null, "correctOption": null, "markScheme": ["point 1", "point 2"]},
           {"number": "2", "marks": 1, "commandTerm": "Identify", "stimulus": null, "kind": "multipleChoice",
            "prompt": "...", "options": ["A text", "B text", "C text", "D text"], "correctOption": 2, "markScheme": ["C"]}
         ]}
        "correctOption" counts from 0. Use "kind": "written" or "multipleChoice" only.
        """
    }

    static func deck(subject: String, topic: String, count: Int) -> String {
        """
        Write \(count) flashcards for IB Diploma \(subject). Topic: \(topic.isEmpty ? "the whole course" : topic). \
        Each card tests one idea, with a short question or term on the front and a precise answer on the back.
        Reply with this JSON and nothing else: {"title": "...", "cards": [{"front": "...", "back": "..."}]}
        """
    }

    static func grading(exam: PracticeExam, written: [(ExamQuestion, String)]) -> String {
        var text = "Grade this IB student's answers for \(exam.subject), \(exam.title). Be fair and strict, as an IB examiner is. " +
            "Award whole marks for each creditable point in the mark scheme that the answer makes, up to the maximum.\n\n"
        for (question, answer) in written {
            text += """
                Question id \(question.id) (\(question.marks) marks, \(question.commandTerm)): \(question.prompt)
                \(question.stimulus.map { "Stimulus: \($0)\n" } ?? "")Mark scheme: \(question.markScheme.joined(separator: " | "))
                Student answer: \(answer)\n\n
                """
        }
        text += """
            Reply with this JSON and nothing else:
            {"results": [{"id": "q1", "awarded": 2, "missed": ["mark scheme point the answer lacked"], "feedback": "one or two sentences"}]}
            """
        return text
    }

    static func mistakes(exam: PracticeExam, result: ExamResult) -> String {
        let weak = result.questions.filter { !$0.missed.isEmpty }
        var text = "An IB student lost marks on these \(exam.subject) questions. Write flashcards that teach exactly the missed points.\n\n"
        for item in weak {
            guard let question = exam.questions.first(where: { $0.id == item.id }) else { continue }
            text += "Question: \(question.prompt)\nMissed: \(item.missed.joined(separator: " | "))\n\n"
        }
        text += "Reply with this JSON and nothing else: {\"title\": \"...\", \"cards\": [{\"front\": \"...\", \"back\": \"...\"}]}"
        return text
    }
}

// MARK: - Reading what comes back

nonisolated enum AIJSON {
    /// The JSON object in a reply, even if the model wrapped it in a code fence or chatter.
    static func object(in text: String) -> Data? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return Data(text[start...end].utf8)
    }

    private struct RawQuestion: Decodable {
        var number: String?
        var marks: LenientInt?
        var commandTerm: String?
        var stimulus: String?
        var prompt: String?
        var kind: String?
        var options: [String]?
        var correctOption: LenientInt?
        var markScheme: [String]?
    }

    private struct RawExam: Decodable {
        var title: String?
        var paper: String?
        var durationMinutes: LenientInt?
        var instructions: String?
        var questions: [RawQuestion]
    }

    /// Models write "4" as often as 4.
    private struct LenientInt: Decodable {
        var value: Int
        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let number = try? box.decode(Int.self) { value = number }
            else if let double = try? box.decode(Double.self) { value = Int(double) }
            else if let text = try? box.decode(String.self), let number = Int(text.filter(\.isNumber)) { value = number }
            else { value = 0 }
        }
    }

    static func exam(from text: String, subject: String, fallbackPaper: String) -> PracticeExam? {
        guard let data = object(in: text), let raw = try? JSONDecoder().decode(RawExam.self, from: data) else { return nil }
        let questions = raw.questions.enumerated().compactMap { index, item -> ExamQuestion? in
            guard let prompt = item.prompt, !prompt.isEmpty else { return nil }
            let options = (item.options ?? []).filter { !$0.isEmpty }
            let isChoice = item.kind?.lowercased().contains("choice") == true && options.count >= 2
            let stimulus = item.stimulus.flatMap { $0.isEmpty || $0.lowercased() == "null" ? nil : $0 }
            return ExamQuestion(
                id: "q\(index + 1)", number: item.number ?? "\(index + 1)", marks: max(item.marks?.value ?? 1, 1),
                commandTerm: item.commandTerm ?? "", stimulus: stimulus, prompt: prompt,
                kind: isChoice ? .multipleChoice : .written, options: isChoice ? options : [],
                correctOption: isChoice ? item.correctOption.map { min(max($0.value, 0), options.count - 1) } : nil,
                markScheme: item.markScheme ?? []
            )
        }
        guard !questions.isEmpty else { return nil }
        return PracticeExam(
            subject: subject, title: raw.title ?? "\(subject) practice exam", paper: raw.paper ?? fallbackPaper,
            durationMinutes: max(raw.durationMinutes?.value ?? 45, 5),
            instructions: raw.instructions ?? "Answer every question. Use the command term to decide how much to write.",
            questions: questions
        )
    }

    private struct RawDeck: Decodable {
        struct Card: Decodable { var front: String?; var back: String? }
        var title: String?
        var cards: [Card]
    }

    static func deck(from text: String) -> (title: String?, cards: [Flashcard])? {
        guard let data = object(in: text), let raw = try? JSONDecoder().decode(RawDeck.self, from: data) else { return nil }
        let cards = raw.cards.compactMap { card -> Flashcard? in
            guard let front = card.front, let back = card.back, !front.isEmpty, !back.isEmpty else { return nil }
            return Flashcard(front: front, back: back)
        }
        return cards.isEmpty ? nil : (raw.title, cards)
    }
}

// MARK: - HTML

/// A self-contained exam page: no scripts from elsewhere, no mark scheme.
nonisolated enum ExamHTML {
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func render(_ exam: PracticeExam) -> String {
        var body = ""
        for question in exam.questions {
            body += "<section class=\"q\" data-id=\"\(question.id)\" data-kind=\"\(question.kind.rawValue)\">"
            body += "<div class=\"head\"><span class=\"num\">\(escape(question.number))</span>"
            if !question.commandTerm.isEmpty { body += "<span class=\"term\">\(escape(question.commandTerm))</span>" }
            body += "<span class=\"marks\">[\(question.marks) mark\(question.marks == 1 ? "" : "s")]</span></div>"
            if let stimulus = question.stimulus { body += "<blockquote class=\"stimulus\">\(escape(stimulus))</blockquote>" }
            body += "<p class=\"prompt\">\(escape(question.prompt))</p>"
            switch question.kind {
            case .multipleChoice:
                for (index, option) in question.options.enumerated() {
                    body += "<label class=\"opt\"><input type=\"radio\" name=\"\(question.id)\" value=\"\(index)\"> " +
                        "<b>\(Character(UnicodeScalar(65 + index) ?? "?")).</b> \(escape(option))</label>"
                }
            case .written:
                body += "<textarea name=\"\(question.id)\" rows=\"\(min(max(question.marks * 2, 4), 16))\" placeholder=\"Your answer\"></textarea>"
            }
            body += "</section>\n"
        }

        return """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(exam.title))</title>
        <style>
        :root { color-scheme: light dark; --bg:#f6f6f9; --card:#fff; --ink:#1c1c22; --dim:#6b6b78; --line:#d9d9e2; --accent:#5b5bd6; }
        @media (prefers-color-scheme: dark) { :root { --bg:#1b1c22; --card:#25262e; --ink:#ececf1; --dim:#9a9aa8; --line:#3a3b46; --accent:#8b8bf0; } }
        body { font: 16px/1.5 -apple-system, system-ui, sans-serif; background: var(--bg); color: var(--ink); margin: 0; padding: 28px 16px 60px; }
        main { max-width: 780px; margin: 0 auto; }
        h1 { font-size: 26px; margin: 0 0 4px; } .meta { color: var(--dim); margin-bottom: 8px; }
        .instructions { background: var(--card); border: 1px solid var(--line); border-radius: 14px; padding: 12px 16px; margin: 14px 0 22px; }
        .q { background: var(--card); border: 1px solid var(--line); border-radius: 16px; padding: 16px 18px; margin-bottom: 16px; }
        .head { display: flex; gap: 10px; align-items: center; margin-bottom: 8px; }
        .num { font-weight: 700; } .term { background: var(--accent); color: #fff; border-radius: 99px; padding: 1px 10px; font-size: 13px; font-weight: 600; }
        .marks { margin-left: auto; color: var(--dim); font-size: 14px; }
        .stimulus { white-space: pre-wrap; margin: 8px 0; padding: 10px 14px; border-left: 4px solid var(--accent); background: rgba(127,127,160,.12); border-radius: 6px; }
        .prompt { margin: 8px 0 12px; white-space: pre-wrap; }
        textarea { width: 100%; box-sizing: border-box; font: inherit; color: inherit; background: transparent; border: 1px solid var(--line); border-radius: 10px; padding: 10px; resize: vertical; }
        .opt { display: block; padding: 8px 10px; border: 1px solid var(--line); border-radius: 10px; margin: 6px 0; cursor: pointer; }
        button { font: inherit; font-weight: 600; background: var(--accent); color: #fff; border: 0; border-radius: 99px; padding: 12px 26px; cursor: pointer; }
        #note { color: var(--dim); margin-top: 10px; }
        </style></head><body><main>
        <h1>\(escape(exam.title))</h1>
        <div class="meta">\(escape(exam.subject)) · \(escape(exam.paper)) · \(exam.durationMinutes) minutes · \(exam.totalMarks) marks</div>
        <div class="instructions">\(escape(exam.instructions))</div>
        \(body)
        <button id="submit" type="button">Submit Exam for Grading</button>
        <div id="note"></div>
        </main>
        <script>
        function pulseCollect() {
          var answers = {};
          document.querySelectorAll('.q').forEach(function (q) {
            var id = q.dataset.id, value = '';
            if (q.dataset.kind === 'multipleChoice') { var c = q.querySelector('input:checked'); value = c ? c.value : ''; }
            else { value = q.querySelector('textarea').value; }
            answers[id] = value;
          });
          return JSON.stringify({ examID: "\(exam.id)", answers: answers });
        }
        document.getElementById('submit').addEventListener('click', function () {
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pulse;
          if (handler) { handler.postMessage(pulseCollect()); document.getElementById('note').textContent = 'Submitted. Grading in PulseHUD…'; }
          else { document.getElementById('note').textContent = 'Open this exam from PulseHUD to have it graded.'; }
        });
        </script></body></html>
        """
    }
}

// MARK: - Grading

nonisolated struct QuestionResult: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var number: String
    var awarded: Int
    var max: Int
    var missed: [String]
    var feedback: String

    /// Where the answer sits, for a quick read.
    var band: String {
        guard max > 0 else { return "—" }
        let share = Double(awarded) / Double(max)
        switch share {
        case 1...: return "Full marks"
        case 0.67...: return "High band"
        case 0.34...: return "Middle band"
        case 0.0001...: return "Low band"
        default: return "No marks"
        }
    }
}

nonisolated struct ExamResult: Codable, Equatable, Sendable {
    var examID: String
    var date = Date.now
    var questions: [QuestionResult]

    var awarded: Int { questions.reduce(0) { $0 + $1.awarded } }
    var max: Int { questions.reduce(0) { $0 + $1.max } }
    var percent: Double { max == 0 ? 0 : Double(awarded) / Double(max) * 100 }
    var headline: String { "\(Int(percent.rounded()))% Graded" }
}

nonisolated enum ExamGrader {
    private struct Graded: Decodable {
        struct Item: Decodable {
            var id: String
            var awarded: Double?
            var missed: [String]?
            var feedback: String?
        }
        var results: [Item]
    }

    /// Multiple choice is marked here. Written answers go to the assistant in one request.
    static func grade(_ exam: PracticeExam, answers: [String: String], ask: (String, String) async throws -> String) async throws -> ExamResult {
        var results: [String: QuestionResult] = [:]
        var written: [(ExamQuestion, String)] = []

        for question in exam.questions {
            let answer = (answers[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var result = QuestionResult(id: question.id, number: question.number, awarded: 0, max: question.marks, missed: [], feedback: "")
            switch question.kind {
            case .multipleChoice:
                let correct = question.correctOption.map(String.init)
                result.awarded = !answer.isEmpty && answer == correct ? question.marks : 0
                if result.awarded == 0 {
                    result.missed = question.markScheme
                    result.feedback = answer.isEmpty ? "Not answered." : "Not the correct option."
                }
            case .written:
                if answer.isEmpty {
                    result.missed = question.markScheme
                    result.feedback = "Not answered."
                } else {
                    written.append((question, answer))
                }
            }
            results[question.id] = result
        }

        if !written.isEmpty {
            let reply = try await ask(ExamPrompts.system, ExamPrompts.grading(exam: exam, written: written))
            guard let data = AIJSON.object(in: reply), let graded = try? JSONDecoder().decode(Graded.self, from: data) else {
                throw AIError.badResponse("The grader's reply could not be read.")
            }
            for item in graded.results {
                guard var result = results[item.id] else { continue }
                result.awarded = min(max(Int((item.awarded ?? 0).rounded()), 0), result.max)
                result.missed = result.awarded == result.max ? [] : (item.missed ?? [])
                result.feedback = item.feedback ?? ""
                results[item.id] = result
            }
        }
        return ExamResult(examID: exam.id, questions: exam.questions.compactMap { results[$0.id] })
    }
}
#endif
