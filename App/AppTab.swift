import EphyraCore
import SwiftUI

enum AppTab: Hashable {
    case home, library, downloads, search
}

/// Not every version of iOS has every symbol.
func symbol(_ name: String, or fallback: String) -> String {
    UIImage(systemName: name) == nil ? fallback : name
}

extension EnvironmentValues {
    /// Opens one of the `musicDestinations` in the current tab, for places where a link does not work.
    @Entry var openPage: (any Hashable) -> Void = { _ in }
    /// Lets the user choose a playlist for a song or album.
    @Entry var addToPlaylist: (ItemID) -> Void = { _ in }
}

extension SearchItem {
    /// For `openPage`. Nil for a song, which has no page and plays instead.
    var page: (any Hashable)? {
        switch self {
        case .artist(let artist): artist
        case .album(let album): HomeItem.album(album)
        case .playlist(let playlist): HomeItem.playlist(playlist)
        case .track: nil
        }
    }
}

extension View {
    /// The pages that can be opened from any tab.
    func musicDestinations(repository: any MusicRepository) -> some View {
        navigationDestination(for: HomeItem.self) { item in
            switch item {
            case .album(let album): AlbumView(album: album, repository: repository)
            case .playlist(let playlist): PlaylistView(playlist: playlist, repository: repository)
            }
        }
        .navigationDestination(for: LibrarySection.self) { section in
            switch section {
            case .playlists: PlaylistsView(repository: repository)
            case .artists: ArtistsView(repository: repository)
            case .albums: AlbumsView(repository: repository)
            case .songs: SongsView(repository: repository)
            case .genres: GenresView(repository: repository)
            }
        }
        .navigationDestination(for: Artist.self) { ArtistView(artist: $0, repository: repository) }
        .navigationDestination(for: ArtistPage.self) { page in
            switch page {
            case .songs(let artist): ArtistSongsView(artist: artist, repository: repository)
            case .albums(let artist): ArtistAlbumsView(artist: artist, repository: repository)
            }
        }
        .navigationDestination(for: Genre.self) { GenreView(genre: $0, repository: repository) }
    }

    /// Puts the mini player above the tab bar, or into it while the bar is minimized.
    @ViewBuilder func miniPlayer(isShown: Bool) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown) { MiniPlayer() }
        } else {
            tabViewBottomAccessory {
                if isShown { MiniPlayer() }
            }
        }
    }
}
