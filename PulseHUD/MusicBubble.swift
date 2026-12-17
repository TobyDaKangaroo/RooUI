#if os(macOS)
import SwiftUI

struct MusicBubble: View {
    let music: MusicController
    let isHUDVisible: Bool

    @AppStorage("studyPlaylists") private var shelf = PlaylistShelf.defaults
    @State private var isPicking = false
    @State private var playing = -1

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    sourceSwitcher
                    playlistButton
                }

                VStack(alignment: .leading, spacing: 2) {
                    if let playing = music.nowPlaying {
                        Text(playing.track).font(.title3.weight(.semibold))
                        Text(playing.artist).foregroundStyle(.secondary)
                        Text(playing.album).font(.caption).foregroundStyle(.tertiary)
                    } else {
                        Text("Nothing playing").font(.title3.weight(.semibold))
                        Text("Press play to start \(music.source.title)").foregroundStyle(.secondary)
                    }
                    if let message = music.message {
                        Text(message).font(.caption).foregroundStyle(.orange)
                    }
                }
                .lineLimit(music.message == nil ? 1 : 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }

            HStack(spacing: 16) {
                GlassCircleButton(label: "Previous", symbol: "backward.fill") {
                    Task { await music.previous() }
                }
                GlassCircleButton(label: music.isPlaying ? "Pause" : "Play", symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 54) {
                    Task { await music.playPause() }
                }
                GlassCircleButton(label: "Next", symbol: "forward.fill") {
                    Task { await music.next() }
                }
            }
        }
    }

    private var playlistButton: some View {
        Button {
            isPicking.toggle()
        } label: {
            Label("Playlists", systemImage: "music.note.list")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPicking) {
            PlaylistPicker(music: music, selected: playing) { index in
                guard shelf.playlists.indices.contains(index) else { return }
                let playlist = shelf.playlists[index]
                Task {
                    if await music.play(playlist) {
                        playing = index
                        isPicking = false
                    }
                }
            }
        }
        .onChange(of: isHUDVisible) { _, isVisible in
            if !isVisible { isPicking = false }
        }
    }

    private var sourceSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(MusicSource.allCases) { source in
                Button {
                    Task { await music.select(source) }
                } label: {
                    Text(source.title)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(music.source == source ? AnyShapeStyle(.primary.opacity(0.18)) : AnyShapeStyle(.clear), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(music.source == source ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.primary.opacity(0.06), in: .capsule)
        .animation(.spring(duration: 0.3), value: music.source)
    }
}
#endif
