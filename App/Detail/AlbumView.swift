import EphyraCore
import SwiftUI

struct AlbumView: View {
    private let repository: any MusicRepository
    @State private var album: Album
    @State private var tracks: Pager<Track>
    @State private var otherAlbums: [Album] = []
    @Environment(Player.self) private var player
    @Environment(Favorites.self) private var favorites
    @Environment(\.openPage) private var openPage
    @Environment(\.addToPlaylist) private var addToPlaylist

    init(album: Album, repository: any MusicRepository) {
        self.repository = repository
        _album = State(initialValue: album)
        // Albums are short enough to load in one go.
        _tracks = State(initialValue: Pager { _ in
            Page(items: try await repository.tracks(inAlbum: album.id), nextOffset: nil)
        })
    }

    /// Nil until the album's artist is known.
    private var openArtist: (() -> Void)? {
        guard let name = album.artist, let id = album.artistID else { return nil }
        return { openPage(Artist(id: id, name: name)) }
    }

    private var detail: String {
        let isLossless = !tracks.items.isEmpty && tracks.items.allSatisfy { $0.isLossless == true }
        let parts = [
            album.genres?.joined(separator: ", "), album.year.map(String.init),
            isLossless ? String(localized: "Lossless") : nil,
        ].compactMap(\.self)
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let discs = Disc.grouping(tracks.items)
        DetailList(
            title: album.title, subtitle: album.artist, openSubtitle: openArtist, detail: detail, overview: album.overview,
            artwork: album.artwork, item: .album(album), tracks: tracks
        ) {
            ForEach(discs) { disc in
                if discs.count > 1 {
                    Text("Disc \(disc.number)")
                        .font(.headline)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                }
                ForEach(disc.tracks) { track in
                    let index = tracks.items.firstIndex { $0.id == track.id } ?? 0
                    // The page already names the album's artist.
                    DetailTrackRow(
                        tracks: tracks, index: index, source: album.title,
                        artist: track.artist == album.artist ? nil : track.artist,
                        leadingWidth: 22, style: .album
                    ) {
                        Text(track.trackNumber.map(String.init) ?? "")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } more: {
            if let artist = album.artist, !otherAlbums.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("More by \(artist)")
                        .font(.title2.bold())
                        .padding(.horizontal)
                        .accessibilityAddTraits(.isHeader)
                    CardRow(items: otherAlbums.map(HomeItem.album))
                }
                .padding(.vertical)
                .listRowInsets(EdgeInsets())
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    let isFavorite = favorites.contains(album)
                    MenuControls(item: .album(album), artist: album.artist, isFavorite: isFavorite) {
                        favorites.set(!isFavorite, for: album.id)
                    }
                    Section {
                        PinButton(item: .album(album))
                        Button("Add to Playlist", systemImage: "text.badge.plus") { addToPlaylist(album.id) }
                    }
                    Section {
                        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                            player.playNext(tracks.items)
                        }
                        .disabled(tracks.items.isEmpty)
                    }
                    if let openArtist {
                        Section { Button("Go to Artist", systemImage: "music.microphone", action: openArtist) }
                    }
                    RemoveDownloadButton(item: .album(album))
                }
            }
        }
        .task {
            // An album opened from a song has only a title and artist yet, and one from Home can be out of date.
            if let full = try? await repository.albums([album.id]).first, full != album {
                withAnimation(Motion.tap) { album = full }
            }
            // An extra, so the page does without it if it cannot be loaded.
            if let others = try? await repository.otherAlbums(byArtistOf: album, limit: 20) {
                withAnimation(Motion.tap) { otherAlbums = others }
            }
        }
    }
}
