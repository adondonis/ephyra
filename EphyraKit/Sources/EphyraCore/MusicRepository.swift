import Foundation

public enum PlaylistOrder: String, CaseIterable, Sendable {
    case name
    /// The ones that songs were added to last come first.
    case recentlyUpdated
    case recentlyCreated
}

public enum AlbumOrder: String, CaseIterable, Sendable {
    case title, artist
    case recentlyAdded
    /// Newest first.
    case releaseDate
}

public enum SongOrder: String, CaseIterable, Sendable {
    case title
    /// By the artist of the album, which keeps albums together.
    case artist
    case recentlyAdded
    case mostPlayed
}

/// What the user can change about a playlist, beyond its name.
public struct PlaylistOptions: Equatable, Sendable {
    /// Whether every user of the server can see it.
    public var isPublic: Bool
    public var canChangeArtwork: Bool

    public init(isPublic: Bool, canChangeArtwork: Bool) {
        self.isPublic = isPublic
        self.canChangeArtwork = canChangeArtwork
    }
}

extension MusicRepository {
    /// By name.
    public func playlists(offset: Int, limit: Int) async throws -> Page<Playlist> {
        try await playlists(sortedBy: .name, offset: offset, limit: limit)
    }

    /// By title.
    public func albums(offset: Int, limit: Int) async throws -> Page<Album> {
        try await albums(sortedBy: .title, offset: offset, limit: limit)
    }

    /// By title.
    public func tracks(offset: Int, limit: Int) async throws -> Page<Track> {
        try await tracks(sortedBy: .title, offset: offset, limit: limit)
    }
}

/// Where views get their music. Downloads can later provide a second implementation.
public protocol MusicRepository: Sendable {
    func musicLibraries() async throws -> [MusicLibrary]
    /// Leaves the music of other libraries out of lists, searches and similar music, but not out of playlists or
    /// anything that is asked for by its ID. Nil shows all.
    func showOnly(_ libraries: [ItemID]?)
    /// Most recently played first. Albums have no play history of their own on the server.
    func recentlyPlayedTracks(limit: Int) async throws -> [Track]
    /// Highest play count first.
    func mostPlayedTracks(limit: Int) async throws -> [Track]
    func recentlyAddedAlbums(limit: Int) async throws -> [Album]
    /// In the order given. Albums that no longer exist are left out.
    func albums(_ ids: [ItemID]) async throws -> [Album]
    /// Albums, playlists and songs, in any order. Those that no longer exist are left out.
    func items(_ ids: [ItemID]) async throws -> [SearchItem]
    /// Newest first, without the album itself. Empty for compilations and unknown artists.
    func otherAlbums(byArtistOf album: Album, limit: Int) async throws -> [Album]
    // Everything in the library.
    /// By name.
    func artists(offset: Int, limit: Int) async throws -> Page<Artist>
    func albums(sortedBy order: AlbumOrder, offset: Int, limit: Int) async throws -> Page<Album>
    func tracks(sortedBy order: SongOrder, offset: Int, limit: Int) async throws -> Page<Track>
    // Those in the library whose name has the text in it, best match first.
    func artists(matching text: String, offset: Int, limit: Int) async throws -> Page<Artist>
    func albums(matching text: String, offset: Int, limit: Int) async throws -> Page<Album>
    func tracks(matching text: String, offset: Int, limit: Int) async throws -> Page<Track>
    /// Different ones each time, from the whole library.
    func randomTracks(limit: Int) async throws -> [Track]
    /// Newest first.
    func albums(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Album>
    /// With everything the server knows about them.
    func artist(_ id: ItemID) async throws -> Artist
    /// Most played first, also as a guest.
    func tracks(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track>
    /// Others in the library, most similar first. Those that are equally similar come in a random order.
    func similarArtists(to id: ItemID, limit: Int) async throws -> [Artist]
    /// - Parameter limit: For each kind of result.
    func search(_ text: String, limit: Int) async throws -> SearchResults
    /// Only genres that have albums.
    func genres(offset: Int, limit: Int) async throws -> Page<Genre>
    func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album>
    /// The favorite songs come first, as a playlist of their own, if there are any.
    func playlists(sortedBy order: PlaylistOrder, offset: Int, limit: Int) async throws -> Page<Playlist>
    /// An empty one, which other users of the server cannot see.
    func createPlaylist(named name: String) async throws
    /// Nil if the user may not edit the playlist.
    func options(ofPlaylist id: ItemID) async throws -> PlaylistOptions?
    func updatePlaylist(_ id: ItemID, name: String, isPublic: Bool) async throws
    /// Only for those whose `PlaylistOptions` allow it.
    func setArtwork(_ jpeg: Data, ofPlaylist id: ItemID) async throws
    /// Ordered by disc, then track number.
    func tracks(inAlbum id: ItemID) async throws -> [Track]
    /// One album after the other, in the order given.
    func tracks(inAlbums ids: [ItemID]) async throws -> [Track]
    /// In playlist order. The same track can appear more than once.
    func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track>
    /// Adds a song, or every song of an album in order, at the end.
    func add(_ item: ItemID, toPlaylist id: ItemID) async throws
    func details(ofTrack id: ItemID) async throws -> TrackDetails
    /// Empty if there are none.
    func lyrics(for track: ItemID) async throws -> [LyricLine]
    func setFavorite(_ isFavorite: Bool, for id: ItemID) async throws
    /// A square image, cropped if needed. The URL holds no credentials and never changes its content.
    func artworkURL(for artwork: Artwork, pixels: Int) -> URL
}
