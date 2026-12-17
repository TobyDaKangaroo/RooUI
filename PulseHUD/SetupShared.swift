#if os(macOS)
import SwiftUI

/// Saving what the setup screens collect, shared by first launch and Settings → Setup / Sources.
@MainActor
enum SetupSaving {
    struct Outcome {
        var failed = false
        var tokenSaved = false
    }

    /// Connects every link that was typed in. Nothing is lost by leaving a field empty.
    static func connect(controller: PanelController, addresses: [FeedSource: String], canvasAddress: String, canvasToken: String) async -> Outcome {
        var outcome = Outcome()
        for feed in controller.feeds where feed.source == .managebac || controller.extras.pamoja {
            let address = (addresses[feed.source] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty, !feed.isConnected else { continue }
            await feed.connect(address)
            outcome.failed = outcome.failed || !feed.isConnected
        }
        let canvas = controller.canvas
        let address = canvasAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = canvasToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if controller.extras.pamoja, !token.isEmpty || address != canvas.baseAddress && !address.isEmpty {
            // An address alone is kept for later, not treated as an error.
            if !token.isEmpty || canvas.hasToken {
                await canvas.configure(address: address, token: token)
                outcome.failed = outcome.failed || canvas.message != nil
                outcome.tokenSaved = canvas.message == nil
            }
        }
        return outcome
    }
}

/// Where each key or link comes from, one tap away from the field that needs it.
struct KeyHelpButton: View {
    @State private var isShowing = false

    var body: some View {
        Button("How to get keys?", systemImage: "questionmark.circle") { isShowing.toggle() }
            .buttonStyle(.link)
            .font(.caption)
            .popover(isPresented: $isShowing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where to find them").font(.headline)
                    line("Canvas token", "Pamoja Canvas → Account → Settings → Approved Integrations → + New Access Token. Expires after 30 days.")
                    line("Calendar feeds", "ManageBac and Pamoja both offer a read-only calendar link. Copy it from their calendar pages.")
                    line("AI keys", "Claude: platform.claude.com. OpenAI: platform.openai.com. Gemini: aistudio.google.com. Or use Ollama, which is free.")
                    Text("API keys are billed separately from Claude Pro or ChatGPT Plus.").font(.caption).foregroundStyle(.secondary)
                    Button("Open README.md", systemImage: "doc.text") { Self.openReadme() }
                }
                .padding(16)
                .frame(width: 340)
            }
    }

    private func line(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout.weight(.semibold))
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func openReadme() {
        NSWorkspace.shared.open(URL(filePath: ClaudeCode.realHome).appending(path: "Documents/Projects/PulseHUD/README.md"))
    }
}

/// Canvas address and token, with the 30-day reminder.
struct CanvasConnectionFields: View {
    let controller: PanelController
    @Binding var address: String
    @Binding var token: String
    var showsTitle = true

    var body: some View {
        let canvas = controller.canvas

        VStack(alignment: .leading, spacing: 6) {
            if showsTitle {
                Label("Pamoja Canvas Modules (optional)", systemImage: "books.vertical.fill").font(.headline)
            }
            TextField("https://pamojaeducation.instructure.com", text: $address).textFieldStyle(.roundedBorder)
            SecureField(canvas.hasToken ? "Token saved. Enter a new one to replace it." : "Personal access token", text: $token)
                .textFieldStyle(.roundedBorder)
            Text("Must be replaced every 30 days").font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Text("Canvas > Account > Settings > New Access Token").font(.caption).foregroundStyle(.secondary)
                Spacer()
                KeyHelpButton()
            }
            if let message = canvas.message {
                Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if canvas.isConfigured {
                HStack {
                    Text(canvas.lastSynced.map { "Synced \($0.formatted(date: .omitted, time: .shortened)) · \(canvas.courses.count) courses" } ?? "Saved")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if canvas.isSyncing { ProgressView().controlSize(.small) }
                    Button("Sync Now") { Task { await canvas.sync(force: true) } }.disabled(canvas.isSyncing)
                    Button("Remove Token", role: .destructive) {
                        canvas.disconnect()
                        controller.grades.clear()
                        address = ""
                    }
                }
            }
        }
    }
}
#endif
