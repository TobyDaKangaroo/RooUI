# PulseHUD

A macOS SwiftUI app: a full-screen blurred overlay of glass bubbles, toggled with Option + Space or from the menu bar.

## Rules

1. **Never manually edit `project.pbxproj`.** This project uses the newer `PulseHUD.xcodeproj/project.xcproj` format, and the same rule applies to it. Add new Swift files inside `PulseHUD/`; Xcode's synchronized folder picks them up automatically. If a build setting must change, use Apple's `xcodeproj` tool (`xcrun xcodeproj setting set <KEY> <VALUE> --target PulseHUD`).
2. **Build and verify every change** with:
   ```sh
   xcodebuild -project PulseHUD.xcodeproj -scheme PulseHUD -destination 'platform=macOS' build
   ```
3. **Use modern SwiftUI and macOS APIs cleanly** (`@Observable`, structured concurrency, no deprecated APIs). Drop to AppKit only where SwiftUI cannot do the job, such as the `NSPanel`.

## Project notes

- There is no `Info.plist` file. It is generated from `INFOPLIST_KEY_*` build settings.
- App Sandbox is on. New capabilities (network, location, and so on) need their build setting enabled.
- Keep App Sandbox on (decided 2026-12-14). It blocks `top`, `ps` and libproc, so PulseHUD cannot list other apps' energy use.
- The Canvas access token lives only in the Keychain (`Keychain.swift`), is sent only to the configured host, and Canvas is only ever read.
- Views read the cached `PanelController.tasks` snapshot. Never merge, sort or parse task lists in a view body or on a timer tick.
- `firefox-extension/` is the companion Firefox add-on. It talks to `FirefoxBridgeManager` on `127.0.0.1:8765`, which accepts only `moz-extension://` origins.
- EventKit cannot tell which reminder lists are shared. Never add reminders to a family list.
- `PulseHUD/PulseHUD.entitlements` holds narrow sandbox exceptions: Apple events to Spotify, Music and Terminal, and read access for Claude Code detection. Add a new target there before scripting or reading it.
- Default actor isolation is `MainActor`.
- The target also lists iOS and visionOS as supported platforms, so keep AppKit code inside `#if os(macOS)`.
- The Study Vault is `~/Library/Application Support/PulseHUD/StudyVault/` (a narrow read-write sandbox exception). Every AI provider, the Terminal bridge and clipboard imports write there through `StudyVault` only, and `index.json` is its cache. Exam HTML never contains the mark scheme.
- The sandbox cannot launch `brew`, `ollama` or `claude`. Those run in a Terminal window (Apple events to Terminal are allowed) and hand results back through `StudyVault/_inbox`. Ollama's model download is streamed over `localhost:11434`. AI keys live only in the Keychain and go only to their own provider.
