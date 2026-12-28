import EphyraCore
import SwiftUI

struct AlbumsView: View {
    @State private var albums: Pager<Album>

    init(repository: any MusicRepository) {
        _albums = State(initialValue: Pager { try await repository.albums(offset: $0, limit: 50) })
    }

    var body: some View {
        PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album)
            .navigationTitle("Albums")
            .toolbarTitleDisplayMode(.large)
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
            .navigationTitle("Albums")
            .toolbarTitleDisplayMode(.large)
    }
}

struct ArtistsView: View {
    @State private var artists: Pager<Artist>

    init(repository: any MusicRepository) {
        _artists = State(initialValue: Pager { try await repository.artists(offset: $0, limit: 100) })
    }

    var body: some View {
        List {
            ForEach(Array(artists.items.enumerated()), id: \.offset) { _, artist in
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
        .navigationTitle("Artists")
        .toolbarTitleDisplayMode(.large)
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
            ForEach(Array(genres.items.enumerated()), id: \.offset) { _, genre in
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
        .navigationTitle("Genres")
        .toolbarTitleDisplayMode(.large)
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
        PagedGrid(pager: albums, empty: "No Albums", item: HomeItem.album)
            .navigationTitle(genre.name)
            .toolbarTitleDisplayMode(.large)
    }
}

struct SongsView: View {
    private let title: LocalizedStringKey
    /// What the player says the songs are from.
    private let source: String
    @State private var tracks: Pager<Track>

    init(repository: any MusicRepository) {
        title = "Songs"
        source = String(localized: "Songs")
        _tracks = State(initialValue: Pager { try await repository.tracks(offset: $0, limit: 200) })
    }

    /// The artist's songs, most played first.
    init(artist: Artist, repository: any MusicRepository) {
        title = "Top Songs"
        source = artist.name
        _tracks = State(initialValue: Pager {
            try await repository.tracks(byArtist: artist.id, offset: $0, limit: 200)
        })
    }

    var body: some View {
        List {
            ForEach(Array(tracks.items.enumerated()), id: \.offset) { index, track in
                PlayableTrackRow(
                    tracks: tracks, index: index, source: source, artist: track.artist,
                    // A library can have tens of thousands.
                    loadsWholeList: false
                ) {
                    ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 4)
                        .frame(width: 44)
                }
                .swipesToQueue(track)
            }
            PagerFooter(pager: tracks)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if tracks.isEmpty { ContentUnavailableView("No Songs", systemImage: "music.note") }
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.large)
    }
}
