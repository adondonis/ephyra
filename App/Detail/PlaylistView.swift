import EphyraCore
import SwiftUI

struct PlaylistView: View {
    let playlist: Playlist
    let repository: any MusicRepository

    @Environment(AppSettings.self) private var settings
    @Environment(EditedPlaylists.self) private var edited

    var body: some View {
        // Separate, because the first list already depends on the order.
        PlaylistPage(playlist: edited.latest(playlist), repository: repository, order: settings.trackOrder(of: playlist.id))
    }
}

private struct PlaylistPage: View {
    let playlist: Playlist
    let repository: any MusicRepository
    let order: TrackOrder
    @State private var tracks: Pager<Track>
    /// The order that `tracks` has.
    @State private var shownOrder: TrackOrder
    /// Nil while it is not known whether the user may edit the playlist, or if they may not.
    @State private var options: PlaylistOptions?
    @State private var isEditing = false
    @Environment(AppSettings.self) private var settings

    init(playlist: Playlist, repository: any MusicRepository, order: TrackOrder) {
        self.playlist = playlist
        self.repository = repository
        self.order = order
        _tracks = State(initialValue: Self.tracks(of: playlist, in: order, from: repository))
        _shownOrder = State(initialValue: order)
    }

    private static func tracks(
        of playlist: Playlist, in order: TrackOrder, from repository: any MusicRepository
    ) -> Pager<Track> {
        Pager { offset in
            // Only the server's own order can come in parts.
            guard order == .playlist else {
                return Page(items: order.sorted(try await repository.allTracks(inPlaylist: playlist.id)), nextOffset: nil)
            }
            return try await repository.tracks(inPlaylist: playlist.id, offset: offset, limit: 100)
        }
    }

    /// The favorite songs come by title, and without a trace of when they were added.
    private var orders: [TrackOrder] {
        playlist.isFavorites ? [.playlist, .artist, .album] : TrackOrder.allCases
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
        .task(id: order) {
            guard order != shownOrder else { return }
            // The old list stays until the new one is there.
            let latest = Self.tracks(of: playlist, in: order, from: repository)
            await latest.loadMore()
            guard !Task.isCancelled else { return }
            tracks = latest
            shownOrder = order
        }
        .task(id: isEditing) {
            // Also after an edit, which can change them.
            guard !isEditing, let latest = try? await repository.options(ofPlaylist: playlist.id) else { return }
            options = latest
        }
        .sheet(isPresented: $isEditing) {
            if let options { PlaylistEditor(playlist: playlist, options: options, repository: repository) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    if options != nil {
                        Button("Edit Playlist", systemImage: "pencil") { isEditing = true }
                    }
                    PinButton(item: .playlist(playlist))
                    Picker(selection: Binding { order } set: { settings.setTrackOrder($0, of: playlist.id) }) {
                        ForEach(orders, id: \.self) { Text(title(of: $0)) }
                    } label: {
                        Label("Sort By", systemImage: "arrow.up.arrow.down")
                    }
                    .pickerStyle(.menu)
                }
            }
        }
    }

    private func title(of order: TrackOrder) -> LocalizedStringKey {
        switch order {
        case .playlist: playlist.isFavorites ? "Title" : "Playlist Order"
        case .recentlyAdded: "Recently Added"
        case .title: "Title"
        case .artist: "Artist"
        case .album: "Album"
        }
    }
}
