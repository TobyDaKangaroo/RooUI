#if os(macOS)
import SwiftUI

/// Settings → Setup / Sources: calendar feeds, the Canvas token and the default playlist.
/// The first-launch walk-through is `OnboardingView`.
struct SetupView: View {
    let controller: PanelController

    @Environment(\.glass) private var glass
    @AppStorage("studyPlaylists") private var shelf = PlaylistShelf.defaults
    @AppStorage("selectedPlaylist") private var selected = -1
    @State private var addresses: [FeedSource: String] = [:]
    @State private var playlistLink = ""
    @State private var canvasAddress = ""
    @State private var canvasToken = ""
    @State private var problem: String?
    @State private var isPicking = false
    @State private var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Setup / Sources").font(.title.weight(.bold))
                Text("Add what you have. Everything can be changed later under Theme & Settings.").foregroundStyle(.secondary)
            }
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(controller.feeds.filter { $0.source == .managebac }, id: \.source) { field($0) }
                    if controller.extras.pamoja {
                        ForEach(controller.feeds.filter { $0.source == .pamoja }, id: \.source) { field($0) }
                        CanvasConnectionFields(controller: controller, address: $canvasAddress, token: $canvasToken)
                    }
                    playlist
                    Text("Feed links and the token work like passwords. Links stay in PulseHUD's preferences, the token in your Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            if let problem {
                Text(problem).font(.callout).foregroundStyle(.orange).padding(.top, 10)
            }

            HStack {
                Button("Close") { controller.finishSetup() }
                Spacer()
                if isSaving { ProgressView().controlSize(.small) }
                Button("Save & Continue", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(isSaving)
            }
            .controlSize(.large)
            .padding(.top, 16)
        }
        .padding(26)
        .frame(width: 560)
        .frame(maxHeight: 640)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            if glass.isSaving || glass.reduceTransparency {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                shape.fill(.regularMaterial)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .onAppear { canvasAddress = controller.canvas.baseAddress }
    }

    private func field(_ feed: CalendarFeed) -> some View {
        FeedSetup(feed: feed, address: Binding(
            get: { addresses[feed.source] ?? "" },
            set: { addresses[feed.source] = $0 }
        ))
    }

    private var playlist: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Default Study Playlist (optional)", systemImage: "music.note.list").font(.headline)
            HStack {
                TextField("Spotify or Apple Music playlist link", text: $playlistLink).textFieldStyle(.roundedBorder)
                Button("Saved or Playing…") { isPicking = true }
                    .popover(isPresented: $isPicking) {
                        PlaylistPicker(music: controller.music, selected: selected, allowsNone: true) { index in
                            selected = index
                            isPicking = false
                        }
                    }
            }
            Text(shelf.playlists.indices.contains(selected) ? "Study sessions play “\(shelf.playlists[selected].name)”." : "No default chosen.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Saves what was entered. Stays open if a link does not work, and nothing is lost by closing.
    private func save() {
        problem = nil
        let link = playlistLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.isEmpty {
            let isSpotify = Playlist.spotifyURI(from: link) != nil
            guard isSpotify || Playlist.appleMusicURL(from: link) != nil else {
                problem = "That is not a Spotify or Apple Music playlist link."
                return
            }
            selected = shelf.save(Playlist(name: "My Study Playlist", spotify: isSpotify ? link : "", appleMusic: isSpotify ? "" : link))
            playlistLink = ""
        }
        isSaving = true
        Task {
            let outcome = await SetupSaving.connect(controller: controller, addresses: addresses, canvasAddress: canvasAddress, canvasToken: canvasToken)
            if outcome.tokenSaved { canvasToken = "" }
            isSaving = false
            if outcome.failed {
                problem = "Something could not be read. Fix it, or choose Close."
            } else {
                controller.finishSetup()
            }
        }
    }
}
#endif
