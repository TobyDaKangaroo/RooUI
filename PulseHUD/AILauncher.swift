#if os(macOS)
import AppKit
import Observation

nonisolated enum ClaudeCode {
    static let installCommand = "curl -fsSL https://claude.ai/install.sh | bash"

    enum Status: Equatable {
        case notInstalled
        case loggedOut(path: String)
        case loggedIn(path: String)

        /// What to run in Terminal, or nil if there is nothing to run.
        var command: String? {
            switch self {
            case .notInstalled: nil
            case .loggedOut(let path): "'\(path)'"
            case .loggedIn(let path): "cd ~/Documents/Projects && '\(path)'"
            }
        }
    }

    /// The real home folder. In the sandbox, `NSHomeDirectory()` is the app's container.
    static var realHome: String {
        getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
    }

    static func status(home: String = realHome, systemPaths: [String] = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]) -> Status {
        let files = FileManager.default
        // attributesOfItem does not follow symlinks, so the link's target needs no sandbox access.
        let candidates = ["\(home)/.local/bin/claude"] + systemPaths
        guard let path = candidates.first(where: { (try? files.attributesOfItem(atPath: $0)) != nil }) else {
            return .notInstalled
        }

        // Only the presence of a signed-in account is checked. Credentials are not read.
        let config = files.contents(atPath: "\(home)/.claude.json")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let isSignedIn = config?["oauthAccount"] != nil
            || files.fileExists(atPath: "\(home)/.claude/.credentials.json")
        return isSignedIn ? .loggedIn(path: path) : .loggedOut(path: path)
    }
}

struct AIApp: Identifiable {
    let title: String
    let symbol: String
    let bundleID: String
    let path: String
    let web: URL

    var id: String { title }

    var installedURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            ?? (FileManager.default.fileExists(atPath: path) ? URL(filePath: path) : nil)
    }

    static let all = [
        AIApp(title: "Claude App", symbol: "sparkles", bundleID: "com.anthropic.claudefordesktop",
              path: "/Applications/Claude.app", web: URL(string: "https://claude.ai/login")!),
        AIApp(title: "ChatGPT", symbol: "bubble.left.and.bubble.right", bundleID: "com.openai.chat",
              path: "/Applications/ChatGPT.app", web: URL(string: "https://chatgpt.com")!),
        AIApp(title: "Gemini", symbol: "diamond", bundleID: "com.google.GeminiMacOS",
              path: "/Applications/Gemini.app", web: URL(string: "https://gemini.google.com")!),
    ]
}

@Observable
final class AILauncher {
    private(set) var message: String?
    /// Set when Claude Code is missing, so the install command can be shown.
    private(set) var showsInstallCommand = false

    /// Returns true if Terminal took over, so the HUD should get out of the way.
    func openClaudeCode() -> Bool {
        message = nil
        guard let command = ClaudeCode.status().command else {
            showsInstallCommand = true
            message = "Claude Code is not installed. Run this in Terminal:"
            NSWorkspace.shared.open(URL(string: "https://claude.ai")!)
            return false
        }
        showsInstallCommand = false

        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = NSAppleScript(source: """
            tell application id "com.apple.Terminal"
                do script "\(escaped)"
                activate
            end tell
            """)
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if let error {
            let denied = error[NSAppleScript.errorNumber] as? Int == errAEEventNotPermitted
            message = denied
                ? "Allow PulseHUD to control Terminal in System Settings > Privacy & Security > Automation."
                : "Terminal did not open: \(error[NSAppleScript.errorMessage] as? String ?? "unknown error")"
            return false
        }
        return true
    }

    /// Opens the desktop app if it is installed, otherwise the sign-in page in the browser.
    func open(_ app: AIApp) {
        message = nil
        showsInstallCommand = false
        if let url = app.installedURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(app.web)
        }
    }

    func copyInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ClaudeCode.installCommand, forType: .string)
    }
}
#endif
