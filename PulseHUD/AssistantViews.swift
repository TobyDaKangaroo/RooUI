#if os(macOS)
import SwiftUI

/// Auto, Claude, OpenAI, Gemini, Ollama or the Terminal bridge. One choice for the whole app.
struct AIProviderPicker: View {
    let assistant: StudyAssistant
    var showsStatus = false

    var body: some View {
        let config = assistant.config
        let isRunning: Bool = { if case .running = assistant.ollama.install { true } else { false } }()

        VStack(alignment: .leading, spacing: 4) {
            Menu {
                ForEach(AIProviderKind.allCases) { kind in
                    Button {
                        config.provider = kind
                    } label: {
                        if config.provider == kind {
                            Label(kind.title, systemImage: "checkmark")
                        } else {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                }
            } label: {
                Label(config.provider.title, systemImage: config.provider.symbol)
            }
            .menuStyle(.button)
            .fixedSize()
            .accessibilityLabel("AI provider")
            if showsStatus {
                Text(config.summary(ollamaRunning: isRunning)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Keys, Ollama and the Terminal bridge, with the Study Vault they all feed.
struct AssistantSettings: View {
    let assistant: StudyAssistant
    /// Keys and Ollama only, for the first-launch card.
    var compact = false

    @State private var keys: [AIProviderKind: String] = [:]
    @State private var showsModels = false

    var body: some View {
        let config = assistant.config
        let ollama = assistant.ollama

        VStack(alignment: .leading, spacing: 12) {
            Text("Every provider fills the same Study Vault, so what you make with one is there for all.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            AIProviderPicker(assistant: assistant, showsStatus: true)

            ForEach(AIProviderKind.cloud) { kind in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SecureField(config.savedKeys.contains(kind) ? "\(kind.title) key saved. Paste a new one to replace it." : "\(kind.title) key", text: Binding(
                            get: { keys[kind] ?? "" }, set: { keys[kind] = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        Button("Save") {
                            config.saveKey(keys[kind] ?? "", for: kind)
                            keys[kind] = ""
                        }
                        .disabled((keys[kind] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
                        if config.savedKeys.contains(kind) {
                            Button("Remove", role: .destructive) { config.removeKey(for: kind) }
                        }
                    }
                }
            }
            Text("Keys stay in your Keychain and are sent only to that provider.").font(.caption).foregroundStyle(.secondary)

            if !compact {
                DisclosureGroup("Models", isExpanded: $showsModels) {
                    VStack(spacing: 6) {
                        modelField("Claude", Bindable(config).claudeModel)
                        modelField("OpenAI", Bindable(config).openAIModel)
                        modelField("Gemini", Bindable(config).geminiModel)
                    }
                    .padding(.top, 6)
                }
            }

            Divider()
            Label("Local Ollama", systemImage: "desktopcomputer").font(.headline)
            HStack {
                Text("Model").foregroundStyle(.secondary)
                TextField(ollama.recommended, text: Bindable(config).ollamaModel).textFieldStyle(.roundedBorder)
            }
            Text("\(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB of memory here, so \(ollama.recommended) is suggested.")
                .font(.caption).foregroundStyle(.secondary)

            switch ollama.install {
            case .unknown: Text("Checking…").font(.caption).foregroundStyle(.secondary)
            case .missing: Text("Ollama is not installed.").font(.callout)
            case .stopped: Text("Ollama is installed but not running.").font(.callout)
            case .running(let models): Text(models.isEmpty ? "Ollama is running, with no models yet." : "Running. Installed: \(models.joined(separator: ", "))").font(.callout)
            }
            switch ollama.phase {
            case .working(let text, let fraction):
                VStack(alignment: .leading, spacing: 4) {
                    if let fraction { ProgressView(value: fraction) } else { ProgressView().controlSize(.small) }
                    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Cancel") { ollama.cancel() }.controlSize(.small)
                }
            case .ready: Label("Ready. Choose Local Ollama above to use it.", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
            case .failed(let message): Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            case .idle: EmptyView()
            }
            Button("Install & Setup Local Ollama", systemImage: "arrow.down.circle") {
                ollama.installAndSetUp(config: config)
            }
            .disabled(ollama.isWorking)
            Text("Installs with Homebrew in a Terminal window if it is missing, starts it, then downloads the model here with live progress.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            if !compact { advanced }
        }
        .task { await assistant.ollama.check() }
    }

    @ViewBuilder private var advanced: some View {
        let config = assistant.config
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Label("Terminal CLI Bridge", systemImage: "terminal").font(.headline)
            Picker("Command", selection: Bindable(config).cli) {
                ForEach(CLITool.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("Runs the command in Terminal, which is how a sandboxed app can use Claude Code or Ollama. The answer comes back through the Study Vault's _inbox folder.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            Divider()
            Label("Study Vault", systemImage: "archivebox").font(.headline)
            Text(StudyVault.defaultRoot.path.replacingOccurrences(of: ClaudeCode.realHome, with: "~"))
                .font(.caption.monospaced()).textSelection(.enabled)
            HStack {
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: StudyVault.defaultRoot, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([StudyVault.defaultRoot])
                }
                Button("Refresh Index") { Task { await assistant.vault.rebuild() } }
            }
        }
    }

    private func modelField(_ title: String, _ binding: Binding<String>) -> some View {
        HStack {
            Text(title).frame(width: 60, alignment: .leading).foregroundStyle(.secondary)
            TextField(title, text: binding).textFieldStyle(.roundedBorder)
        }
        .font(.callout)
    }
}

/// "Generate HTML Practice Exam" for any subject, module or task, and the other ways to fill the vault.
struct GenerateCard: View {
    let controller: PanelController

    @State private var subject = ""
    @State private var topic = ""
    @State private var style = PaperStyle.paper1
    @State private var count = 6
    @Environment(\.glass) private var glass

    var body: some View {
        let assistant = controller.assistant
        let busy = assistant.isWorking

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Practice Material", systemImage: "doc.text.magnifyingglass").font(.title3.weight(.semibold))
                Spacer()
                AIProviderPicker(assistant: assistant)
                Button("Close", systemImage: "xmark") { assistant.request = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }

            HStack {
                TextField("Subject, such as Biology HL", text: $subject).textFieldStyle(.roundedBorder)
                let known = controller.knownSubjects
                if !known.isEmpty {
                    Menu("Subjects") {
                        ForEach(known, id: \.self) { name in Button(name) { subject = name } }
                    }
                    .fixedSize()
                }
            }
            TextField("Topic or task, such as Cell membranes", text: $topic).textFieldStyle(.roundedBorder)
            HStack {
                Picker("Paper", selection: $style) {
                    ForEach(PaperStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                Stepper("\(count) questions", value: $count, in: 3...12)
            }

            HStack {
                Button("Generate HTML Practice Exam", systemImage: "doc.richtext") {
                    assistant.generateExam(subject: subject, topic: topic, style: style, count: count)
                }
                .buttonStyle(.borderedProminent)
                Button("Flashcards", systemImage: "rectangle.stack") {
                    assistant.generateDeck(subject: subject, topic: topic, count: 12)
                }
            }
            .disabled(busy)

            HStack {
                Button("Copy Prompt for Another AI", systemImage: "doc.on.doc") {
                    assistant.copyPrompt(subject: subject, topic: topic, style: style, count: count)
                }
                Button("Import from Clipboard", systemImage: "square.and.arrow.down") {
                    assistant.importClipboard(subject: subject, topic: topic)
                }
            }
            .controlSize(.small)
            .disabled(busy)

            if busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(assistant.progress).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { assistant.cancel() }
                }
                .font(.callout)
            }
            if let notice = assistant.notice {
                Text(notice).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .frame(width: 520)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
            if glass.isSaving || glass.reduceTransparency { shape.fill(Color(nsColor: .windowBackgroundColor)) } else { shape.fill(.regularMaterial) }
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .onAppear {
            if let request = assistant.request {
                subject = request.subject
                topic = request.topic
            }
        }
    }
}

/// Goes through a deck's due cards: front, reveal, then right or wrong.
struct FlashcardReview: View {
    let controller: PanelController
    @State var deck: Deck

    @State private var queue: [String] = []
    @State private var isRevealed = false
    @State private var started = false
    @State private var correct = 0
    @Environment(\.glass) private var glass

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(deck.title, systemImage: "rectangle.stack").font(.headline)
                Spacer()
                Button("Done") { controller.assistant.finishReview(deck) }
            }
            if let id = queue.first, let card = deck.cards.first(where: { $0.id == id }) {
                Text("\(queue.count) left").font(.caption).foregroundStyle(.secondary)
                Text(card.front).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                if isRevealed {
                    Text(card.back).font(.title3).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    HStack {
                        Button("Missed It") { answer(card, false) }
                        Button("Got It") { answer(card, true) }.buttonStyle(.borderedProminent)
                    }
                } else {
                    Button("Show Answer") { isRevealed = true }.buttonStyle(.borderedProminent)
                }
            } else {
                Text(started ? "All done: \(correct) right this time." : "Nothing is due in this deck.").font(.title3)
            }
        }
        .padding(22)
        .frame(width: 520)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
            if glass.isSaving || glass.reduceTransparency { shape.fill(Color(nsColor: .windowBackgroundColor)) } else { shape.fill(.regularMaterial) }
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .onAppear {
            let now = Date.now
            queue = deck.cards.filter { $0.due <= now }.map(\.id)
            started = !queue.isEmpty
        }
    }

    private func answer(_ card: Flashcard, _ isRight: Bool) {
        if let index = deck.cards.firstIndex(where: { $0.id == card.id }) {
            deck.cards[index] = card.answered(correctly: isRight)
        }
        if isRight { correct += 1 }
        controller.assistant.saveProgress(deck)
        // A missed card comes round again in this sitting.
        queue.removeFirst()
        if !isRight { queue.append(card.id) }
        isRevealed = false
    }
}

/// Home: due flashcards and recent exams, ready to resume.
struct VaultQuickResume: View {
    let controller: PanelController

    var body: some View {
        let vault = controller.assistant.vault

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Study Vault", systemImage: "archivebox").font(.headline)
                if vault.dueTotal > 0 {
                    Text("\(vault.dueTotal) due").font(.caption.weight(.bold))
                        .padding(.horizontal, 8).padding(.vertical, 2).background(.tint.opacity(0.35), in: .capsule)
                }
                Spacer()
                Button("New", systemImage: "plus") { controller.assistant.openGenerator() }
                    .controlSize(.small)
            }
            if vault.dueDecks.isEmpty, vault.recentExams.isEmpty {
                Text(vault.hasLoaded ? "Nothing yet. Make a practice exam or a deck of flashcards." : "Loading…")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(vault.dueDecks.prefix(2)) { deck in
                row(deck.title, "\(deck.dueCount()) due · \(deck.subject)", "rectangle.stack") { controller.assistant.startReview(deck.id) }
            }
            ForEach(vault.recentExams.prefix(vault.dueDecks.isEmpty ? 3 : 2)) { exam in
                row(exam.title, exam.score.map { "\(Int($0.rounded()))% · \(exam.subject)" } ?? "Not graded · \(exam.subject)", "doc.richtext") {
                    Task { await controller.assistant.openExam(exam.id) }
                }
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
#endif
