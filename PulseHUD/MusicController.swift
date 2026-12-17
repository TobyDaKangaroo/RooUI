#if os(macOS)
import AppKit
import Observation

enum MusicSource: String, CaseIterable, Identifiable {
    case spotify, appleMusic

    var id: Self { self }
    var title: String { self == .spotify ? "Spotify" : "Apple Music" }
    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var other: MusicSource { self == .spotify ? .appleMusic : .spotify }
}

struct NowPlaying: Equatable {
    var isPlaying: Bool
    var track: String
    var artist: String
    var album: String
}

/// Controls Spotify or Apple Music through Apple events.
///
/// Scripts run only against an app that is already running, so polling never launches one.
@Observable
final class MusicController {
    private(set) var source = MusicSource(rawValue: UserDefaults.standard.string(forKey: "musicSource") ?? "") ?? .spotify {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "musicSource") }
    }
    private(set) var nowPlaying: NowPlaying?
    private(set) var message: String?

    var isPlaying: Bool { nowPlaying?.isPlaying == true }

    @ObservationIgnored var pollInterval = Duration.seconds(2)
    @ObservationIgnored private var allowed: Set<MusicSource> = []
    @ObservationIgnored private var scripts: [String: NSAppleScript] = [:]
    @ObservationIgnored private var isSwitching = false
    @ObservationIgnored private var isFading = false

    /// Polls until the surrounding task is cancelled.
    func run() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: pollInterval)
        }
    }

    /// The playlist (Apple Music) or track (Spotify) playing now, ready to save.
    /// Spotify does not tell scripts which playlist a track is playing from.
    func captureCurrent() async -> Playlist? {
        message = nil
        guard await canControl(source) else {
            message = message ?? "Open \(source.title) and play something first."
            return nil
        }
        switch source {
        case .spotify:
            let result = execute("""
                tell application id "\(source.bundleID)"
                    return {spotify url of current track, name of current track, artist of current track}
                end tell
                """)
            if let result, result.numberOfItems == 3,
               let uri = result.atIndex(1)?.stringValue.flatMap(Playlist.spotifyURI(from:)) {
                let name = [result.atIndex(2)?.stringValue, result.atIndex(3)?.stringValue]
                    .compactMap(\.self).joined(separator: " — ")
                return Playlist(name: name, spotify: uri, appleMusic: "", tag: "Track")
            }
        case .appleMusic:
            let result = execute("tell application id \"\(source.bundleID)\" to get name of current playlist")
            if let name = result?.stringValue, !name.isEmpty {
                return Playlist(name: name, spotify: "", appleMusic: name)
            }
        }
        message = "Nothing in \(source.title) to save. Start playing first."
        return nil
    }

    func playPause() async {
        if isRunning(source) {
            // The button changes at once; the player is asked on the next turn.
            nowPlaying?.isPlaying.toggle()
            await Task.yield()
            await send("playpause", to: source)
            await refresh()
        } else {
            await launchAndPlay(source)
        }
    }

    func next() async {
        await send("next track", to: source)
        await refresh()
    }

    func previous() async {
        await send("previous track", to: source)
        await refresh()
    }

    /// Fades out whichever player is playing, pauses it and restores its volume.
    func fadeOutAndPause(duration: TimeInterval = 4.0) async {
        guard !isFading else { return }
        isFading = true
        defer { isFading = false }

        for player in [source, source.other] where await snapshot(of: player)?.isPlaying == true {
            await VolumeFade.run(
                duration: duration,
                read: { await self.volume(of: player) },
                write: { await self.send("set sound volume to \($0)", to: player) },
                pause: { await self.send("pause", to: player) }
            )
        }
        await refresh(force: true)
    }

    /// Plays a saved playlist in the active app, opening it first if needed.
    func play(_ playlist: Playlist, fadingIn: Bool = false) async -> Bool {
        guard !isSwitching, !isFading else { return false }
        message = nil

        let command: String
        switch source {
        case .spotify:
            guard let uri = Playlist.spotifyURI(from: playlist.spotify) else {
                message = "“\(playlist.name)” has nothing saved for Spotify."
                return false
            }
            command = "play track \"\(uri)\""
        case .appleMusic:
            if let url = Playlist.appleMusicURL(from: playlist.appleMusic) {
                await open(link: url)
                return false
            }
            let name = playlist.appleMusic.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                message = "“\(playlist.name)” has nothing saved for Apple Music."
                return false
            }
            let escaped = name
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            command = "play playlist \"\(escaped)\""
        }

        isSwitching = true
        defer { isSwitching = false }

        // Only one app should be audible.
        if await snapshot(of: source.other)?.isPlaying == true {
            await send("pause", to: source.other)
        }
        let player = source
        // Ease in: start quietly, then climb back to the volume the player was at.
        var target: Int?
        if fadingIn, await open(player), let current = await volume(of: player), current > VolumeFade.floor,
           await send("set sound volume to \(VolumeFade.floor)", to: player) {
            target = current
        }
        let started = await launchAndSend(command, to: source)
        if let target {
            if started {
                isFading = true
                await VolumeFade.rise(
                    to: target,
                    write: { await self.send("set sound volume to \($0)", to: player) },
                    read: { await self.volume(of: player) }
                )
                isFading = false
            } else {
                await send("set sound volume to \(target)", to: player)
            }
        }
        if !started, message == nil {
            message = source == .appleMusic
                ? "Apple Music has no playlist called “\(playlist.appleMusic)”."
                : "Spotify could not play “\(playlist.name)”."
        }
        return started
    }

    /// Music cannot reliably start a playlist from a link, so this shows it there instead.
    private func open(link: URL) async {
        guard let music = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicSource.appleMusic.bundleID) else {
            message = "Apple Music is not installed."
            return
        }
        if await snapshot(of: source.other)?.isPlaying == true {
            await send("pause", to: source.other)
        }
        _ = try? await NSWorkspace.shared.open([link], withApplicationAt: music, configuration: NSWorkspace.OpenConfiguration())
        message = "Opened in Music. Press play there."
    }

    private func volume(of player: MusicSource) async -> Int? {
        guard await canControl(player) else { return nil }
        return execute("tell application id \"\(player.bundleID)\" to get sound volume").map { Int($0.int32Value) }
    }

    /// Pauses the current app, opens the chosen one if needed and starts it playing.
    func select(_ newSource: MusicSource) async {
        guard newSource != source, !isSwitching else { return }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: newSource.bundleID) != nil else {
            message = "\(newSource.title) is not installed."
            return
        }
        isSwitching = true
        defer { isSwitching = false }

        await send("pause", to: source)
        source = newSource
        nowPlaying = nil
        message = nil
        await launchAndPlay(newSource)
    }

    private func launchAndPlay(_ target: MusicSource) async {
        await launchAndSend("play", to: target)
    }

    /// Starts the player in the background if it is not running.
    private func open(_ target: MusicSource) async -> Bool {
        if isRunning(target) { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.bundleID) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        try? await Task.sleep(for: .seconds(1))
        return isRunning(target)
    }

    @discardableResult
    private func launchAndSend(_ command: String, to target: MusicSource) async -> Bool {
        if !isRunning(target) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.bundleID) else {
                message = "\(target.title) is not installed."
                return false
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
        // A freshly launched player needs a moment before it accepts events.
        var sent = false
        for _ in 0..<10 {
            sent = await send(command, to: target)
            if sent || message != nil { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        await refresh(force: true)
        return sent
    }

    private func refresh(force: Bool = false) async {
        guard force || !isSwitching else { return }
        let selected = await snapshot(of: source)
        // Follow whichever player is actually playing.
        if selected?.isPlaying != true, let other = await snapshot(of: source.other), other.isPlaying {
            source = source.other
            nowPlaying = other
        } else {
            nowPlaying = selected
        }
    }

    private func snapshot(of target: MusicSource) async -> NowPlaying? {
        guard await canControl(target) else { return nil }
        let result = execute("""
            tell application id "\(target.bundleID)"
                if player state is playing then
                    set playback to "playing"
                else if player state is paused then
                    set playback to "paused"
                else
                    return {"stopped"}
                end if
                return {playback, name of current track, artist of current track, album of current track}
            end tell
            """)
        guard let result, result.numberOfItems == 4 else { return nil }
        func text(_ index: Int) -> String { result.atIndex(index)?.stringValue ?? "" }
        return NowPlaying(isPlaying: text(1) == "playing", track: text(2), artist: text(3), album: text(4))
    }

    @discardableResult
    private func send(_ command: String, to target: MusicSource) async -> Bool {
        guard await canControl(target) else { return false }
        return execute("tell application id \"\(target.bundleID)\" to \(command)") != nil
    }

    private func isRunning(_ target: MusicSource) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID).isEmpty
    }

    private func canControl(_ target: MusicSource) async -> Bool {
        guard isRunning(target) else { return false }
        if allowed.contains(target) { return true }
        switch await Self.requestAutomation(bundleID: target.bundleID) {
        case noErr:
            allowed.insert(target)
            message = nil
            return true
        case OSStatus(errAEEventNotPermitted):
            message = "Allow PulseHUD to control \(target.title) in System Settings > Privacy & Security > Automation."
            return false
        default:
            return false
        }
    }

    /// Shows the system consent prompt if needed. It blocks, so it runs off the main actor.
    @concurrent private nonisolated static func requestAutomation(bundleID: String) async -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
    }

    private func execute(_ body: String) -> NSAppleEventDescriptor? {
        let script = scripts[body] ?? NSAppleScript(source: "with timeout of 2 seconds\n\(body)\nend timeout")
        scripts[body] = script
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
#endif
