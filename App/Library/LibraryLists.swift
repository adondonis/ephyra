import EphyraCore
import SwiftUI

struct AlbumsView: View {
    let repository: any MusicRepository

    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        SortedPages(order: $settings.albumOrder, title: \.title, prompt: "Search Albums") { [repository] order, offset in
            // Smaller at first, to show something soon.
            try await repository.albums(sortedBy: order, offset: offset, limit: offset == 0 ? 50 : 200)
        } content: { albums, order in
            PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album, key: key(in: order)) {
                PlayButtons(source: String(localized: "Albums"), repository: repository) {
                    // A library can have thousands. The ids also have to fit into an address.
                    try await repository.tracks(inAlbums: albums.items.prefix(50).map(\.id))
                }
            }
            .letterIndex(for: albums, key: key(in: order))
        } search: { [repository] text, offset in
            try await repository.albums(matching: text, offset: offset, limit: 50)
        } results: { albums in
            PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album)
        }
        .libraryTitle(Text("Albums"))
    }

    private func key(in order: AlbumOrder) -> ((Album) -> SortKey?)? {
        switch order {
        case .title: \.sortKey
        case .artist: { $0.artist.map(SortKey.name) }
        case .recentlyAdded, .releaseDate: nil
        }
    }
}

private extension Album {
    var sortKey: SortKey? { .sortName(sortName ?? title) }
}

private extension AlbumOrder {
    var title: LocalizedStringKey {
        switch self {
        case .title: "Title"
        case .artist: "Artist"
        case .recentlyAdded: "Recently Added"
        case .releaseDate: "Release Date"
        }
    }
}

/// All albums by one artist, newest first.
struct ArtistAlbumsView: View {
    @State private var albums: Pager<Album>

    init(artist: Artist, repository: any MusicRepository) {
        _albums = State(initialValue: Pager {
            try await repository.albums(byArtist: artist.id, offset: $0, limit: 50)
        })
    }

    var body: some View {
        PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album)
            .libraryTitle(Text("Albums"))
    }
}

struct ArtistsView: View {
    private let repository: any MusicRepository
    @State private var artists: Pager<Artist>
    @State private var searchText = ""

    init(repository: any MusicRepository) {
        self.repository = repository
        _artists = State(initialValue: Pager { try await repository.artists(offset: $0, limit: 100) })
    }

    private func key(of artist: Artist) -> SortKey? { .sortName(artist.sortName ?? artist.name) }

    var body: some View {
        SearchablePages(text: $searchText, prompt: "Search Artists") { [repository] text, offset in
            try await repository.artists(matching: text, offset: offset, limit: 100)
        } content: {
            list(of: artists, key: key(of:))
                .letterIndex(for: artists, key: key(of:))
        } results: { artists in
            list(of: artists, key: nil)
        }
        .libraryTitle(Text("Artists"))
    }

    private func list(of artists: Pager<Artist>, key: ((Artist) -> SortKey?)?) -> some View {
        List {
            LetteredRows(items: artists.items, key: key) { _, artist in
                NavigationLink(value: artist) { ArtistRow(artist: artist) }
            }
            PagerFooter(pager: artists)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if artists.isEmpty { ContentUnavailableView("No Artists", systemImage: "music.microphone") }
        }
    }
}

struct ArtistRow: View {
    let artist: Artist

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(artwork: artist.artwork, pixels: 150, cornerRadius: 24)
                .frame(width: 48)
            Text(artist.name)
                .lineLimit(1)
        }
    }
}

struct GenresView: View {
    @State private var genres: Pager<Genre>

    init(repository: any MusicRepository) {
        _genres = State(initialValue: Pager { try await repository.genres(offset: $0, limit: 100) })
    }

    var body: some View {
        List {
            LetteredRows(items: genres.items, key: { .sortName($0.sortName ?? $0.name) }) { _, genre in
                NavigationLink(genre.name, value: genre)
            }
            PagerFooter(pager: genres)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if genres.isEmpty { ContentUnavailableView("No Genres", systemImage: "guitars") }
        }
        .libraryTitle(Text("Genres"))
    }
}

struct GenreView: View {
    let genre: Genre
    @State private var albums: Pager<Album>

    init(genre: Genre, repository: any MusicRepository) {
        self.genre = genre
        _albums = State(initialValue: Pager {
            try await repository.albums(inGenre: genre.id, offset: $0, limit: 50)
        })
    }

    var body: some View {
        PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album, key: \.sortKey)
            .libraryTitle(Text(genre.name))
    }
}

/// Every song in the library.
struct SongsView: View {
    let repository: any MusicRepository

    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let source = String(localized: "Songs")
        SortedPages(order: $settings.songOrder, title: \.title, prompt: "Search Songs") { [repository] order, offset in
            // Smaller at first, to show something soon.
            try await repository.tracks(sortedBy: order, offset: offset, limit: offset == 0 ? 200 : 500)
        } content: { tracks, order in
            SongList(tracks: tracks, source: source, key: key(in: order)) {
                PlayButtons(source: source, repository: repository) { tracks.items }
            }
            .letterIndex(for: tracks, key: key(in: order))
        } search: { [repository] text, offset in
            try await repository.tracks(matching: text, offset: offset, limit: 100)
        } results: { tracks in
            SongList(tracks: tracks, source: source) { EmptyView() }
        }
        .libraryTitle(Text("Songs"))
    }

    private func key(in order: SongOrder) -> ((Track) -> SortKey?)? {
        switch order {
        case .title: { .name($0.title) }
        case .artist: { $0.albumArtist.map(SortKey.name) }
        case .recentlyAdded, .mostPlayed: nil
        }
    }
}

private extension SongOrder {
    var title: LocalizedStringKey {
        switch self {
        case .title: "Title"
        case .artist: "Artist"
        case .recentlyAdded: "Recently Added"
        case .mostPlayed: "Most Played"
        }
    }
}

/// The artist's songs, most played first.
struct ArtistSongsView: View {
    private let artist: Artist
    @State private var tracks: Pager<Track>

    init(artist: Artist, repository: any MusicRepository) {
        self.artist = artist
        _tracks = State(initialValue: Pager {
            try await repository.tracks(byArtist: artist.id, offset: $0, limit: 200)
        })
    }

    var body: some View {
        SongList(tracks: tracks, source: artist.name) { EmptyView() }
            .libraryTitle(Text("Top Songs"))
    }
}

private struct SongList<Header: View>: View {
    let tracks: Pager<Track>
    /// What the player says the songs are from.
    let source: String
    /// What the songs are sorted by. Nil if they are not in alphabetical order.
    var key: ((Track) -> SortKey?)?
    /// Shown above the songs, if there are any.
    @ViewBuilder let header: Header

    var body: some View {
        List {
            LetteredRows(items: tracks.items, key: key) { index, track in
                PlayableTrackRow(
                    tracks: tracks, index: index, source: source, artist: track.artist,
                    // A library can have tens of thousands.
                    loadsWholeList: false
                ) {
                    ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 4)
                        .frame(width: 44)
                }
                .swipesToQueue(track)
            } header: {
                header
            }
            PagerFooter(pager: tracks)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if tracks.isEmpty { ContentUnavailableView("No Songs", systemImage: "music.note") }
        }
    }
}
