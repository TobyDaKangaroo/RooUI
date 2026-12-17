#if os(macOS)
import Foundation

/// The "Brain State" focus and break rhythms.
nonisolated enum StudyPreset: String, CaseIterable, Identifiable {
    case ignition, classic, deep, recall, review, hour, ultradian

    var id: Self { self }

    var focusMinutes: Int {
        switch self {
        case .ignition: 15
        case .classic: 25
        case .deep: 45
        case .recall: 40
        case .review: 20
        case .hour: 60
        case .ultradian: 90
        }
    }

    var breakMinutes: Int {
        switch self {
        case .ignition, .classic: 5
        case .deep: 10
        case .recall: 10
        case .review: 5
        case .hour: 10
        case .ultradian: 20
        }
    }

    var title: String {
        switch self {
        case .ignition: "Gentle Start"
        case .classic: "Classic Pomodoro"
        case .deep: "Deep Focus"
        case .recall: "HTML Practice Exam"
        case .review: "Light Flashcard Review"
        case .hour: "Full Hour"
        case .ultradian: "Ultradian Deep Sprint"
        }
    }

    var subtitle: String {
        switch self {
        case .ignition: "Low-Friction Ignition"
        case .classic: "Steady Rhythmic Focus"
        case .deep: "Analytical Deep Work"
        case .recall: "Test Yourself"
        case .review: "Easy Pass"
        case .hour: "Long Block"
        case .ultradian: "Marathon"
        }
    }

    var purpose: String {
        switch self {
        case .ignition: "Overcoming task paralysis & dopamine activation when energy or motivation is low."
        case .classic: "Balanced rhythm to prevent cognitive fatigue."
        case .deep: "Sustained analytical concentration with full synaptic recovery."
        case .recall: "Retrieving from memory, under something like exam conditions."
        case .review: "A short, gentle pass over notes or flashcards."
        case .hour: "One long, steady block for a whole task."
        case .ultradian: "Full natural brain alertness cycle for heavy coding, building, or exam prep."
        }
    }

    var tip: String {
        switch self {
        case .ignition: "Just 15 minutes—starting small is what gets you moving."
        case .classic: "Work in one steady beat, then really step away for five."
        case .deep: "Give hard problems room to settle, then take the whole break."
        case .recall: "Close your notes. Answer first, then check and mark what you missed."
        case .review: "Skim, flag what feels shaky, and stop there."
        case .hour: "An hour is plenty. Stand up properly when it ends."
        case .ultradian: "90m matches your brain's natural ultradian alertness peak—protect this block."
        }
    }
}

/// Words for the coaching banner and the wrap-up card.
nonisolated enum Coaching {
    /// - Parameters:
    ///   - total: reminders plus ManageBac deadlines due this week.
    ///   - urgent: items that are overdue, due soon or high priority.
    ///   - isCrunchWeek: three or more ManageBac deadlines in the next seven days.
    static func message(total: Int, urgent: Int, isCrunchWeek: Bool = false, name: String?) -> String {
        if isCrunchWeek {
            return "Heavy assessment week\(name.map { ", \($0)" } ?? "")—pick one deadline, give it a single calm block, then take your break. Sleep counts as revision too."
        }
        let you = name.map { ", \($0)" } ?? ""
        if total >= 8 || urgent >= 3 {
            return "Hey\(name.map { " \($0)" } ?? ""), I can see you have a lot on your plate today—let's break this down one calm block at a time so you get through it without burning out."
        }
        switch total {
        case 0: return "Your reminders are completely clear. Use this session to explore, build, or get ahead."
        case 1, 2: return "Light list today—perfect window for deep, unhurried focus on what matters most."
        default: return "Steady pace today\(you). Knock out your top priority first and the rest will feel effortless."
        }
    }

    static func recoveryTip(afterMinutes minutes: Int) -> String {
        minutes <= 25
            ? "20-20-20 rule: look 20ft away for 20s."
            : "Stand up, stretch, and hydrate."
    }
}

/// Today's completed focus time, kept in UserDefaults under a key per day.
nonisolated enum FocusStreak {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "focusMinutes-%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    static func log(minutes: Int, note: String, date: Date = .now, defaults: UserDefaults = .standard) {
        let minutesKey = key(for: date)
        defaults.set(defaults.integer(forKey: minutesKey) + minutes, forKey: minutesKey)

        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            let notesKey = minutesKey + "-notes"
            defaults.set((defaults.stringArray(forKey: notesKey) ?? []) + [note], forKey: notesKey)
        }
    }
}
#endif
