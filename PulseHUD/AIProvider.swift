#if os(macOS)
import AppKit
import Observation

/// Who answers. Every one of them writes into the same Study Vault.
nonisolated enum AIProviderKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto, claude, openAI, gemini, ollama, terminal

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Auto"
        case .claude: "Claude API"
        case .openAI: "OpenAI API"
        case .gemini: "Gemini API"
        case .ollama: "Local Ollama"
        case .terminal: "Terminal CLI Bridge"
        }
    }

    var symbol: String {
        switch self {
        case .auto: "wand.and.stars"
        case .claude: "sparkles"
        case .openAI: "bubble.left.and.bubble.right"
        case .gemini: "diamond"
        case .ollama: "desktopcomputer"
        case .terminal: "terminal"
        }
    }

    /// The providers that need a key.
    static let cloud: [AIProviderKind] = [.claude, .openAI, .gemini]
}

nonisolated enum CLITool: String, CaseIterable, Identifiable, Sendable {
    case claude = "claude -p", ollama = "ollama run"

    var id: Self { self }
}

nonisolated enum AIError: LocalizedError {
    case notConfigured(String)
    case http(Int, String)
    case badResponse(String)
    case cli(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let text), .badResponse(let text), .cli(let text): text
        case .http(let code, let body): "The service answered \(code). \(body)"
        }
    }
}

/// What a request needs, copied out of the interface so it can travel off the main actor.
nonisolated struct AISettings: Sendable {
    var provider = AIProviderKind.auto
    var keys: [AIProviderKind: String] = [:]
    var claudeModel = "claude-sonnet-5-5"
    var openAIModel = "gpt-4.1"
    var geminiModel = "gemini-2.5-flash"
    var ollamaModel = ""
    var cli = CLITool.claude
}

@Observable
final class AIConfig {
    var provider: AIProviderKind { didSet { UserDefaults.standard.set(provider.rawValue, forKey: "aiProvider") } }
    var claudeModel: String { didSet { UserDefaults.standard.set(claudeModel, forKey: "aiClaudeModel") } }
    var openAIModel: String { didSet { UserDefaults.standard.set(openAIModel, forKey: "aiOpenAIModel") } }
    var geminiModel: String { didSet { UserDefaults.standard.set(geminiModel, forKey: "aiGeminiModel") } }
    var ollamaModel: String { didSet { UserDefaults.standard.set(ollamaModel, forKey: "aiOllamaModel") } }
    var cli: CLITool { didSet { UserDefaults.standard.set(cli.rawValue, forKey: "aiCLI") } }
    /// Which keys are saved. Held here so views never read the Keychain while drawing.
    private(set) var savedKeys: Set<AIProviderKind> = []

    init() {
        let defaults = UserDefaults.standard
        provider = defaults.string(forKey: "aiProvider").flatMap(AIProviderKind.init(rawValue:)) ?? .auto
        let base = AISettings()
        claudeModel = defaults.string(forKey: "aiClaudeModel") ?? base.claudeModel
        openAIModel = defaults.string(forKey: "aiOpenAIModel") ?? base.openAIModel
        geminiModel = defaults.string(forKey: "aiGeminiModel") ?? base.geminiModel
        ollamaModel = defaults.string(forKey: "aiOllamaModel") ?? ""
        cli = defaults.string(forKey: "aiCLI").flatMap(CLITool.init(rawValue:)) ?? .claude
        savedKeys = Set(AIProviderKind.cloud.filter { Self.secret($0).read() != nil })
    }

    static func secret(_ kind: AIProviderKind) -> KeychainSecret {
        KeychainSecret(service: (Bundle.main.bundleIdentifier ?? "PulseHUD") + ".ai", account: kind.rawValue)
    }

    func saveKey(_ key: String, for kind: AIProviderKind) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AIProviderKind.cloud.contains(kind), !trimmed.isEmpty else { return }
        if Self.secret(kind).save(trimmed) { savedKeys.insert(kind) }
    }

    func removeKey(for kind: AIProviderKind) {
        Self.secret(kind).delete()
        savedKeys.remove(kind)
    }

    func settings() -> AISettings {
        var keys: [AIProviderKind: String] = [:]
        for kind in savedKeys { keys[kind] = Self.secret(kind).read() }
        return AISettings(provider: provider, keys: keys, claudeModel: claudeModel, openAIModel: openAIModel,
                          geminiModel: geminiModel, ollamaModel: ollamaModel, cli: cli)
    }

    /// One line for the status under the picker.
    func summary(ollamaRunning: Bool) -> String {
        switch provider {
        case .auto: savedKeys.isEmpty && !ollamaRunning ? "Auto: nothing is set up yet." : "Auto picks the first one that is ready."
        case .claude, .openAI, .gemini: savedKeys.contains(provider) ? "Uses your \(provider.title) key." : "No key saved for \(provider.title)."
        case .ollama: ollamaRunning ? "Runs on this Mac." : "Ollama is not running."
        case .terminal: "Runs \(cli.rawValue) in a Terminal window."
        }
    }
}

/// Runs one command in a Terminal window. Terminal is the only program the sandbox lets PulseHUD script.
@MainActor
enum TerminalRunner {
    /// Returns a message if it did not work.
    static func run(_ command: String, activate: Bool = true) -> String? {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = NSAppleScript(source: """
            tell application id "com.apple.Terminal"
                do script "\(escaped)"
                \(activate ? "activate" : "")
            end tell
            """)
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        guard let error else { return nil }
        return error[NSAppleScript.errorNumber] as? Int == errAEEventNotPermitted
            ? "Allow PulseHUD to control Terminal in System Settings > Privacy & Security > Automation."
            : "Terminal did not open: \(error[NSAppleScript.errorMessage] as? String ?? "unknown error")"
    }
}

nonisolated struct AIEndpoints: Sendable {
    var anthropic = URL(string: "https://api.anthropic.com")!
    var openAI = URL(string: "https://api.openai.com")!
    var gemini = URL(string: "https://generativelanguage.googleapis.com")!
    var ollama = URL(string: "http://localhost:11434")!
}

/// Sends a prompt to the chosen provider and returns its text. Nothing here touches the main actor,
/// except the one closure that opens Terminal.
nonisolated struct AIClient: Sendable {
    var settings: AISettings
    var endpoints = AIEndpoints()
    var inbox = StudyVault.defaultRoot.appending(path: "_inbox", directoryHint: .isDirectory)
    var terminal: @Sendable @MainActor (String) -> String? = { TerminalRunner.run($0, activate: false) }
    var cliWaitSeconds = 900.0
    /// Where Claude Code lives, if it is signed in.
    var claudePath: @Sendable () -> String? = { if case .loggedIn(let path) = ClaudeCode.status() { path } else { nil } }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 1800
        return URLSession(configuration: configuration)
    }()

    /// What Auto would use right now.
    func resolve() async -> AIProviderKind {
        guard settings.provider == .auto else { return settings.provider }
        for kind in AIProviderKind.cloud where !(settings.keys[kind] ?? "").isEmpty { return kind }
        if await OllamaAPI.isRunning(endpoints.ollama), !settings.ollamaModel.isEmpty { return .ollama }
        if case .loggedIn = ClaudeCode.status() { return .terminal }
        return .auto
    }

    func complete(system: String, prompt: String) async throws -> String {
        switch await resolve() {
        case .claude: return try await send(Self.anthropicRequest(base: endpoints.anthropic, key: try key(.claude), model: settings.claudeModel, system: system, prompt: prompt), Self.anthropicText)
        case .openAI: return try await send(Self.openAIRequest(base: endpoints.openAI, key: try key(.openAI), model: settings.openAIModel, system: system, prompt: prompt), Self.openAIText)
        case .gemini: return try await send(Self.geminiRequest(base: endpoints.gemini, key: try key(.gemini), model: settings.geminiModel, system: system, prompt: prompt), Self.geminiText)
        case .ollama:
            guard !settings.ollamaModel.isEmpty else { throw AIError.notConfigured("Choose or install an Ollama model in Settings first.") }
            return try await send(Self.ollamaRequest(base: endpoints.ollama, model: settings.ollamaModel, system: system, prompt: prompt), Self.ollamaText)
        case .terminal: return try await viaTerminal(system: system, prompt: prompt)
        case .auto: throw AIError.notConfigured("No assistant is set up. Add an API key, install Ollama, or use the Terminal CLI Bridge in Settings.")
        }
    }

    private func key(_ kind: AIProviderKind) throws -> String {
        guard let key = settings.keys[kind], !key.isEmpty else { throw AIError.notConfigured("No \(kind.title) key is saved. Add one in Settings.") }
        return key
    }

    private func send(_ request: URLRequest, _ parse: (Data) -> String?) async throws -> String {
        let (data, response) = try await Self.session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw AIError.http(code, String(decoding: data.prefix(300), as: UTF8.self))
        }
        guard let text = parse(data), !text.isEmpty else { throw AIError.badResponse("The reply was empty or in an unexpected shape.") }
        return text
    }

    // MARK: Requests, kept separate so they can be checked without a network

    private static func json(_ url: URL, headers: [String: String], body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func anthropicRequest(base: URL, key: String, model: String, system: String, prompt: String) -> URLRequest {
        json(base.appending(path: "v1/messages"), headers: ["x-api-key": key, "anthropic-version": "2023-06-01"],
             body: ["model": model, "max_tokens": 8000, "system": system, "messages": [["role": "user", "content": prompt]]])
    }

    static func openAIRequest(base: URL, key: String, model: String, system: String, prompt: String) -> URLRequest {
        json(base.appending(path: "v1/chat/completions"), headers: ["authorization": "Bearer \(key)"],
             body: ["model": model, "response_format": ["type": "json_object"],
                    "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]])
    }

    static func geminiRequest(base: URL, key: String, model: String, system: String, prompt: String) -> URLRequest {
        json(base.appending(path: "v1beta/models/\(model):generateContent"), headers: ["x-goog-api-key": key],
             body: ["systemInstruction": ["parts": [["text": system]]], "contents": [["role": "user", "parts": [["text": prompt]]]],
                    "generationConfig": ["responseMimeType": "application/json"]])
    }

    static func ollamaRequest(base: URL, model: String, system: String, prompt: String) -> URLRequest {
        json(base.appending(path: "api/chat"), headers: [:],
             body: ["model": model, "stream": false, "think": false, "format": "json",
                    "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]])
    }

    private static func dictionary(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func anthropicText(_ data: Data) -> String? {
        (dictionary(data)?["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
    }

    static func openAIText(_ data: Data) -> String? {
        ((dictionary(data)?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
    }

    static func geminiText(_ data: Data) -> String? {
        let content = (dictionary(data)?["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any]
        return (content?["parts"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
    }

    static func ollamaText(_ data: Data) -> String? {
        (dictionary(data)?["message"] as? [String: Any])?["content"] as? String
    }

    // MARK: Terminal bridge

    /// Writes the prompt into the vault's inbox, has Terminal run the CLI over it, and waits for the answer file.
    /// The student sees the command run, and Claude Code or Ollama can be signed in as they normally are.
    private func viaTerminal(system: String, prompt: String) async throws -> String {
        let id = UUID().uuidString.prefix(8).lowercased()
        let files = FileManager.default
        try files.createDirectory(at: inbox, withIntermediateDirectories: true)
        let promptFile = inbox.appending(path: "\(id).prompt.txt")
        let outFile = inbox.appending(path: "\(id).out.txt")
        let errFile = inbox.appending(path: "\(id).err.txt")
        let doneFile = inbox.appending(path: "\(id).done")
        let script = inbox.appending(path: "\(id).sh")
        defer { for file in [promptFile, outFile, errFile, doneFile, script] { try? files.removeItem(at: file) } }

        try "\(system)\n\n\(prompt)".write(to: promptFile, atomically: true, encoding: .utf8)
        let command: String
        switch settings.cli {
        case .claude:
            let path = claudePath() ?? "claude"
            command = "'\(path)' -p \"$(cat '\(promptFile.path)')\""
        case .ollama:
            guard !settings.ollamaModel.isEmpty else { throw AIError.notConfigured("Choose an Ollama model in Settings first.") }
            command = "ollama run '\(settings.ollamaModel)' \"$(cat '\(promptFile.path)')\""
        }
        try """
            #!/bin/bash
            echo "PulseHUD is asking your assistant. This window can be closed when it finishes."
            \(command) > '\(outFile.path)' 2> '\(errFile.path)'
            echo $? > '\(doneFile.path)'
            """.write(to: script, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        if let problem = await terminal("bash '\(script.path)'") { throw AIError.cli(problem) }

        let deadline = Date.now.addingTimeInterval(cliWaitSeconds)
        while !files.fileExists(atPath: doneFile.path) {
            try Task.checkCancellation()
            guard Date.now < deadline else { throw AIError.cli("The Terminal command took too long. Check its window.") }
            try await Task.sleep(for: .seconds(1.5))
        }
        let status = (try? String(contentsOf: doneFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
        let output = (try? String(contentsOf: outFile, encoding: .utf8)) ?? ""
        guard status == "0", !output.isEmpty else {
            let detail = ((try? String(contentsOf: errFile, encoding: .utf8)) ?? "").prefix(300)
            throw AIError.cli("The command failed (\(status)). \(detail)")
        }
        return output
    }
}

// MARK: - Ollama

nonisolated enum OllamaAPI {
    struct Progress: Equatable, Sendable {
        var status: String
        var fraction: Double?
    }

    static func isRunning(_ base: URL = AIEndpoints().ollama) async -> Bool {
        await models(base) != nil
    }

    /// Installed model names, or nil if the server is not answering.
    static func models(_ base: URL = AIEndpoints().ollama) async -> [String]? {
        var request = URLRequest(url: base.appending(path: "api/tags"))
        request.timeoutInterval = 1.5
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["models"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
    }

    /// Downloads a model, reporting as it goes. The server streams one JSON object per line.
    static func pull(_ model: String, base: URL = AIEndpoints().ollama, progress: @Sendable (Progress) -> Void) async throws {
        var request = URLRequest(url: base.appending(path: "api/pull"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "stream": true])
        request.timeoutInterval = 3600

        let (bytes, response) = try await AIClient.session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw AIError.http((response as? HTTPURLResponse)?.statusCode ?? 0, "Ollama could not pull “\(model)”. Check the model name.")
        }
        for try await line in bytes.lines {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            if let message = object["error"] as? String { throw AIError.badResponse(message) }
            let total = (object["total"] as? Double) ?? 0
            let done = (object["completed"] as? Double) ?? 0
            progress(Progress(status: object["status"] as? String ?? "", fraction: total > 0 ? done / total : nil))
        }
    }

    static func recommendedModel(memoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String {
        memoryBytes >= 15 * 1_073_741_824 ? "gemma4:12b" : "qwen3.5:4b"
    }

    static let binaryPaths = ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]
    static let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]

    static func installedBinary(_ files: FileManager = .default) -> String? { binaryPaths.first { files.fileExists(atPath: $0) } }
    static func brew(_ files: FileManager = .default) -> String? { brewPaths.first { files.fileExists(atPath: $0) } }
    static var appURL: URL? {
        let workspace = NSWorkspace.shared
        return workspace.urlForApplication(withBundleIdentifier: "com.electron.ollama")
            ?? (FileManager.default.fileExists(atPath: "/Applications/Ollama.app") ? URL(filePath: "/Applications/Ollama.app") : nil)
    }
}

/// One-click install, start and model download for Ollama.
@Observable
final class OllamaSetup {
    enum Phase: Equatable {
        case idle
        case working(String, Double?)
        case ready
        case failed(String)
    }

    enum Install: Equatable { case unknown, missing, stopped, running([String]) }

    private(set) var install = Install.unknown
    private(set) var phase = Phase.idle
    var isWorking: Bool { if case .working = phase { true } else { false } }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var endpoint = AIEndpoints().ollama
    /// Seconds to wait for the install and for the server, shortened in tests.
    @ObservationIgnored var patience = 900.0

    var recommended: String { OllamaAPI.recommendedModel() }

    func check() async {
        if let models = await OllamaAPI.models(endpoint) {
            install = .running(models)
        } else {
            install = OllamaAPI.installedBinary() != nil || OllamaAPI.appURL != nil ? .stopped : .missing
        }
    }

    func cancel() {
        task?.cancel()
        phase = .idle
    }

    func installAndSetUp(config: AIConfig, model: String? = nil) {
        guard !isWorking else { return }
        let target = (model ?? (config.ollamaModel.isEmpty ? recommended : config.ollamaModel))
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await run(target)
                config.ollamaModel = target
                phase = .ready
            } catch is CancellationError {
                phase = .idle
            } catch {
                phase = .failed(error.localizedDescription)
            }
            await check()
        }
    }

    private func run(_ model: String) async throws {
        phase = .working("Looking for Ollama…", nil)
        await check()

        if install == .missing {
            if let brew = OllamaAPI.brew() {
                phase = .working("Installing with Homebrew. Watch the Terminal window.", nil)
                if let problem = TerminalRunner.run("\(brew) install ollama && \(brew) services start ollama") { throw AIError.cli(problem) }
            } else {
                phase = .working("Download Ollama in your browser, open it once, and this continues by itself.", nil)
                NSWorkspace.shared.open(URL(string: "https://ollama.com/download")!)
            }
        } else if case .stopped = install {
            phase = .working("Starting Ollama…", nil)
            if let app = OllamaAPI.appURL {
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            } else if let brew = OllamaAPI.brew() {
                if let problem = TerminalRunner.run("\(brew) services start ollama", activate: false) { throw AIError.cli(problem) }
            }
        }

        let deadline = Date.now.addingTimeInterval(patience)
        while !(await OllamaAPI.isRunning(endpoint)) {
            try Task.checkCancellation()
            guard Date.now < deadline else { throw AIError.cli("Ollama did not start. Open it once and try again.") }
            try await Task.sleep(for: .seconds(2))
        }

        let have = await OllamaAPI.models(endpoint) ?? []
        if !have.contains(where: { $0 == model || $0 == "\(model):latest" }) {
            phase = .working("Downloading \(model)…", 0)
            let setup = self
            try await OllamaAPI.pull(model, base: endpoint) { progress in
                Task { @MainActor in setup.phase = .working(progress.status.isEmpty ? "Downloading \(model)…" : progress.status.capitalized, progress.fraction) }
            }
        }
    }
}
#endif
