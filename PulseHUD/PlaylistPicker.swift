#if os(macOS)
import SwiftUI

/// Saved playlists as buttons. Nothing has to be typed or pasted by hand except a name.
struct PlaylistPicker: View {
    let music: MusicController
    /// The ticked preset, or -1.
    let selected: Int
    /// Offers "No soundtrack", for Study Mode.
    var allowsNone = false
    let choose: (Int) -> Void

    @AppStorage("studyPlaylists") private var shelf = PlaylistShelf.defaults
    @AppStorage("selectedPlaylist") private var storedSelection = -1
    /// The preset being named, and its position if it already exists.
    @State private var draft: (playlist: Playlist, index: Int?)?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Playlists · \(music.source.title)").font(.headline)

            if draft != nil {
                editor
            } else {
                list
                Divider()
                adding
            }

            if let message = problem ?? music.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 6) {
                if allowsNone {
                    row(title: "No soundtrack", tag: nil, isSelected: selected == -1) { choose(-1) }
                }
                ForEach(Array(shelf.playlists.enumerated()), id: \.offset) { index, playlist in
                    HStack(spacing: 6) {
                        row(title: playlist.name, tag: playlist.tag, isSelected: selected == index) { choose(index) }
                        Menu {
                            Button("Rename or Tag") { draft = (playlist, index) }
                            Button("Remove", role: .destructive) {
                                storedSelection = shelf.remove(at: index, selected: storedSelection)
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Edit \(playlist.name)")
                    }
                }
            }
        }
        .frame(height: min(CGFloat(shelf.playlists.count + (allowsNone ? 1 : 0)) * 40, 220))
    }

    private func row(title: String, tag: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "music.note")
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                if let tag {
                    Text(tag).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.45)) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Save Current Playing", systemImage: "plus.circle") {
                problem = nil
                Task {
                    if let playlist = await music.captureCurrent() {
                        draft = (playlist, nil)
                    }
                }
            }
            HStack {
                // The system button reads the clipboard only when clicked.
                PasteButton(payloadType: String.self) { strings in
                    addCopiedLink(strings.first ?? "")
                }
                Text("a copied playlist link")
            }
            Text(music.source == .spotify
                ? "Spotify only reveals the current track. For a playlist: right-click it in Spotify, Share, Copy link, then Paste."
                : "Save Current Playing keeps the playlist that is playing in Music.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var editor: some View {
        TextField("Name", text: Binding(
            get: { draft?.playlist.name ?? "" },
            set: { draft?.playlist.name = $0 }
        ))
        .textFieldStyle(.roundedBorder)
        .onSubmit(saveDraft)

        HStack(spacing: 5) {
            ForEach(Playlist.tags, id: \.self) { tag in
                let isOn = draft?.playlist.tag == tag
                Button(tag) { draft?.playlist.tag = isOn ? nil : tag }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(isOn ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(.primary.opacity(0.1)), in: .capsule)
            }
        }

        HStack {
            Button("Save", action: saveDraft)
                .buttonStyle(.borderedProminent)
                .disabled(draft?.playlist.name.trimmingCharacters(in: .whitespaces).isEmpty != false)
            Button("Cancel") { draft = nil }
        }
    }

    private func addCopiedLink(_ text: String) {
        problem = nil
        let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uri = Playlist.spotifyURI(from: link) {
            draft = (Playlist(name: "", spotify: uri, appleMusic: ""), nil)
        } else if Playlist.appleMusicURL(from: link) != nil {
            draft = (Playlist(name: "", spotify: "", appleMusic: link), nil)
        } else {
            problem = "The clipboard has no Spotify or Apple Music playlist link."
        }
    }

    private func saveDraft() {
        guard let draft else { return }
        var playlist = draft.playlist
        playlist.name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !playlist.name.isEmpty else { return }
        if let index = draft.index, shelf.playlists.indices.contains(index) {
            shelf.playlists[index] = playlist
        } else {
            _ = shelf.save(playlist)
        }
        self.draft = nil
    }
}
#endif
