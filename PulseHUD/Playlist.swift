#if os(macOS)
import Foundation

/// One saved study soundtrack, with a target for each music app.
nonisolated struct Playlist: Codable, Equatable {
    var name: String
    /// A `spotify:playlist:` URI or an open.spotify.com link.
    var spotify: String
    /// The name of a playlist in the Apple Music library.
    var appleMusic: String
    /// A short label such as "Lo-Fi".
    var tag: String?

    static let tags = ["Lo-Fi", "Deep Focus", "Ambient", "Classical", "Energy"]

    /// A music.apple.com playlist link, or nil if the text is something else, such as a name.
    static func appleMusicURL(from text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host() == "music.apple.com",
              url.pathComponents.contains("playlist") else { return nil }
        return url
    }

    /// The canonical URI of a playlist, album or track, or nil. The ID is restricted
    /// to letters and digits, so the result is safe to place inside a script.
    static func spotifyURI(from text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.wholeMatch(of: /spotify:(playlist|album|track):([A-Za-z0-9]+)/) {
            return "spotify:\(match.1):\(match.2)"
        }
        if let match = text.wholeMatch(of: /https:\/\/open\.spotify\.com\/(?:intl-[a-z-]+\/)?(playlist|album|track)\/([A-Za-z0-9]+)\/?(?:\?.*)?/) {
            return "spotify:\(match.1):\(match.2)"
        }
        return nil
    }
}

/// The saved playlists, in a form `@AppStorage` can hold.
nonisolated struct PlaylistShelf: RawRepresentable, Equatable {
    var playlists: [Playlist]

    static let defaults = PlaylistShelf(playlists: [
        Playlist(name: "Lo-Fi Beats", spotify: "spotify:playlist:37i9dQZF1DWWQRwui0ExPn", appleMusic: "Lo-Fi Beats"),
        Playlist(name: "Deep Focus Instrumental", spotify: "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ", appleMusic: "Deep Focus Instrumental"),
        Playlist(name: "Brown Noise / Ambient", spotify: "spotify:playlist:37i9dQZF1DX4hpot8sYudB", appleMusic: "Brown Noise / Ambient"),
    ])

    init(playlists: [Playlist]) {
        self.playlists = playlists
    }

    init?(rawValue: String) {
        guard let playlists = try? JSONDecoder().decode([Playlist].self, from: Data(rawValue.utf8)) else { return nil }
        self.playlists = playlists
    }

    /// Saves a preset, joining one of the same name so it can cover both music apps.
    /// Returns where it ended up.
    mutating func save(_ playlist: Playlist) -> Int {
        if let index = playlists.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(playlist.name) == .orderedSame }) {
            if !playlist.spotify.isEmpty { playlists[index].spotify = playlist.spotify }
            if !playlist.appleMusic.isEmpty { playlists[index].appleMusic = playlist.appleMusic }
            playlists[index].tag = playlist.tag ?? playlists[index].tag
            return index
        }
        playlists.append(playlist)
        return playlists.count - 1
    }

    /// Removes a preset. Returns where the selection (-1 for none) now points.
    mutating func remove(at index: Int, selected: Int) -> Int {
        guard playlists.indices.contains(index) else { return selected }
        playlists.remove(at: index)
        if selected == index { return -1 }
        return selected > index ? selected - 1 : selected
    }

    // Sorted keys make the string stable, which `==` on a RawRepresentable relies on.
    var rawValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(playlists)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
#endif
