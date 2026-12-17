#if os(macOS)
import SwiftUI

/// A quiet, dismissible reminder that the Canvas token is running out.
struct TokenWarningPill: View {
    let controller: PanelController
    let text: String

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            Text(text).font(.callout.weight(.medium)).lineLimit(1)
            Button("Update Token") {
                // The setup page is waiting when the HUD is opened again with the new token.
                controller.isSetupOpen = true
                openURL(TokenExpiry.settingsPage)
            }
            .controlSize(.small)
            Button("Dismiss until tomorrow", systemImage: "xmark") { controller.dismissTokenWarning() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .surface(in: Capsule())
    }
}

/// Marks and comments from teachers, with a way to act on each.
struct FeedbackList: View {
    let controller: PanelController

    @State private var subject = ""
    @State private var title = ""
    @State private var comment = ""
    @State private var handled: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let items = controller.teacherFeedback

            if items.isEmpty {
                Text(controller.extras.pamoja && controller.canvas.isConfigured
                    ? "No graded work or comments yet. You can add your own notes below."
                    : "Add feedback from ManageBac or a lesson below.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { card($0) }
                    }
                }
            }

            if let message = controller.reminders.message {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
            HStack {
                TextField("Subject", text: $subject).frame(width: 110)
                TextField("Assignment", text: $title).frame(width: 190)
                TextField("What the teacher said", text: $comment).onSubmit(add)
                Button("Add Note", action: add)
                    .disabled(title.isEmpty || comment.isEmpty)
            }
            .textFieldStyle(.roundedBorder)
        }
    }

    private func card(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Pill(item.subject, color: item.isOwnNote ? .indigo : .teal)
                Text(item.title).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                if let score = item.score {
                    Text(score).font(.callout.weight(.bold)).monospacedDigit()
                }
                Text(item.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let comment = item.comment {
                Text(comment).font(.callout).lineLimit(3).textSelection(.enabled)
            }
            HStack {
                if let done = handled[item.id] {
                    Label(done, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                } else {
                    Button("Follow-up Task") { followUp(item, sprint: false) }
                    Button("Revision Sprint") { followUp(item, sprint: true) }
                }
                Spacer()
                if let url = item.url, url.scheme == "https" {
                    Link("Open in Canvas", destination: url)
                }
                if item.isOwnNote {
                    Button("Delete", role: .destructive) {
                        controller.feedbackNotes.removeAll { $0.id == item.id }
                    }
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func followUp(_ item: FeedbackItem, sprint: Bool) {
        // Marked at once, so a second click does not make a second reminder.
        handled[item.id] = "Added to Reminders"
        Task {
            if await !controller.followUp("Follow up: \(item.title) (\(item.subject))", startingSprint: sprint) {
                handled[item.id] = nil
            }
        }
    }

    private func add() {
        let title = title.trimmingCharacters(in: .whitespaces)
        let comment = comment.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !comment.isEmpty else { return }
        let subject = subject.trimmingCharacters(in: .whitespaces)
        controller.feedbackNotes.append(FeedbackItem(
            id: "note-\(UUID().uuidString)", subject: subject.isEmpty ? "Note" : subject,
            title: title, comment: comment, date: .now, isOwnNote: true
        ))
        self.title = ""
        self.comment = ""
    }
}

/// Optional things to glance at during a break.
struct BreakCatchUp: View {
    let controller: PanelController

    @State private var isHidden = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        let items = controller.tasks.catchUp
        let minutes = controller.pomodoro.preset.breakMinutes

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(minutes)-Min Break Catch-Up", systemImage: "cup.and.saucer")
                    .font(.headline)
                Spacer()
                Button(isHidden ? "Show" : "Just Rest") { isHidden.toggle() }
                    .controlSize(.small)
            }
            if !isHidden {
                if items.isEmpty {
                    Text("Nothing new. Stretch, drink some water.")
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(items) { card($0) }
                    }
                }
            }
        }
    }

    private func card(_ item: CatchUpItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.title).font(.callout.weight(.semibold)).lineLimit(2)
            Text(item.detail).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Got It") { controller.dismissCard(item.id) }
                if let target = item.targetID {
                    Button("Add to Next Sprint") {
                        controller.focusTargetID = target
                        controller.dismissCard(item.id)
                    }
                } else if item.kind == .feedback {
                    Button("Add to Next Sprint") { remind("Follow up: \(item.title)", item.id, focus: true) }
                }
                if item.kind != .heavyDay {
                    Button("Review Later") { remind("Review: \(item.title)", item.id, focus: false) }
                }
                Spacer()
                if item.kind == .feedback, let url = item.url, url.scheme == "https" {
                    // Canvas is only read here, so replies are written there.
                    Button("Reply in Canvas") { openURL(url) }
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func remind(_ title: String, _ id: String, focus: Bool) {
        controller.dismissCard(id)
        Task {
            guard await controller.followUp(title, startingSprint: false), focus else { return }
            // The newest reminder with this title is the one just made.
            if let made = controller.reminders.items.last(where: { $0.title == title }) {
                controller.focusTargetID = "reminder-\(made.id)"
            }
        }
    }
}
#endif
