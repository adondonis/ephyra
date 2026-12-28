import EphyraCore
import SwiftUI

struct PlaylistView: View {
    let playlist: Playlist
    @State private var tracks: Pager<Track>

    init(playlist: Playlist, repository: any MusicRepository) {
        self.playlist = playlist
        _tracks = State(initialValue: Pager {
            try await repository.tracks(inPlaylist: playlist.id, offset: $0, limit: 100)
        })
    }

    var body: some View {
        DetailList(
            title: playlist.title, subtitle: nil, detail: playlist.trackCount.map(songCount),
            artwork: playlist.artwork, item: .playlist(playlist), playlist: playlist, tracks: tracks
        ) {
            // By position, because a playlist can hold the same track more than once.
            ForEach(Array(tracks.items.enumerated()), id: \.offset) { index, track in
                DetailTrackRow(
                    tracks: tracks, index: index, source: playlist.title, playlist: playlist, artist: track.artist,
                    leadingWidth: 48, style: .playlist
                ) {
                    ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 5)
                        .frame(width: 48)
                }
            }
        } more: {
            EmptyView()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") { PinButton(item: .playlist(playlist)) }
            }
        }
    }
}
