import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The server, with the downloads standing in for whatever they hold while it does not answer.
public struct OfflineRepository: MusicRepository, PlaybackSource {
    private let server: any MusicRepository & PlaybackSource
    private let downloads: Downloads
    /// How long to wait for the server if there is something to show without it.
    private let patience: Duration

    public init(server: any MusicRepository & PlaybackSource, downloads: Downloads, patience: Duration = .seconds(3)) {
        self.server = server
        self.downloads = downloads
        self.patience = patience
    }

    private struct TooSlow: Error {}

    private func latest<Value: Sendable>(
        _ ask: @escaping @Sendable () async throws -> Value, or saved: Value?
    ) async throws -> Value {
        guard let saved else { return try await ask() }
        do {
            return try await withThrowingTaskGroup(of: Value.self) { group in
                group.addTask { try await ask() }
                group.addTask {
                    try await Task.sleep(for: patience)
                    throw TooSlow()
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        } catch JellyfinError.unauthorized {
            throw JellyfinError.unauthorized
        } catch {
            try Task.checkCancellation()
            return saved
        }
    }

    // MARK: Also without the server

    public func tracks(inAlbum id: ItemID) async throws -> [Track] {
        try await latest({ try await server.tracks(inAlbum: id) }, or: downloads.tracks(of: id))
    }

    public func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        // All that is left, whatever the limit, because it is there anyway.
        let saved = await downloads.tracks(of: id).map { Page(items: Array($0.dropFirst(offset)), nextOffset: nil) }
        return try await latest({ try await server.tracks(inPlaylist: id, offset: offset, limit: limit) }, or: saved)
    }

    public func details(ofTrack id: ItemID) async throws -> TrackDetails {
        try await latest({ try await server.details(ofTrack: id) }, or: downloads.details(of: id))
    }

    public func lyrics(for track: ItemID) async throws -> [LyricLine] {
        try await latest({ try await server.lyrics(for: track) }, or: downloads.lyrics(of: track))
    }

    // MARK: Only from the server

    public func musicLibraries() async throws -> [MusicLibrary] { try await server.musicLibraries() }
    public func showOnly(_ libraries: [ItemID]?) { server.showOnly(libraries) }
    public func recentlyPlayedTracks(limit: Int) async throws -> [Track] {
        try await server.recentlyPlayedTracks(limit: limit)
    }
    public func mostPlayedTracks(limit: Int) async throws -> [Track] { try await server.mostPlayedTracks(limit: limit) }
    public func recentlyAddedAlbums(limit: Int) async throws -> [Album] {
        try await server.recentlyAddedAlbums(limit: limit)
    }
    public func albums(_ ids: [ItemID]) async throws -> [Album] { try await server.albums(ids) }
    public func items(_ ids: [ItemID]) async throws -> [SearchItem] { try await server.items(ids) }
    public func otherAlbums(byArtistOf album: Album, limit: Int) async throws -> [Album] {
        try await server.otherAlbums(byArtistOf: album, limit: limit)
    }
    public func artists(offset: Int, limit: Int) async throws -> Page<Artist> {
        try await server.artists(offset: offset, limit: limit)
    }
    public func albums(sortedBy order: AlbumOrder, offset: Int, limit: Int) async throws -> Page<Album> {
        try await server.albums(sortedBy: order, offset: offset, limit: limit)
    }
    public func tracks(sortedBy order: SongOrder, offset: Int, limit: Int) async throws -> Page<Track> {
        try await server.tracks(sortedBy: order, offset: offset, limit: limit)
    }
    public func artists(matching text: String, offset: Int, limit: Int) async throws -> Page<Artist> {
        try await server.artists(matching: text, offset: offset, limit: limit)
    }
    public func albums(matching text: String, offset: Int, limit: Int) async throws -> Page<Album> {
        try await server.albums(matching: text, offset: offset, limit: limit)
    }
    public func tracks(matching text: String, offset: Int, limit: Int) async throws -> Page<Track> {
        try await server.tracks(matching: text, offset: offset, limit: limit)
    }
    public func randomTracks(limit: Int) async throws -> [Track] { try await server.randomTracks(limit: limit) }
    public func tracks(inAlbums ids: [ItemID]) async throws -> [Track] { try await server.tracks(inAlbums: ids) }
    public func albums(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        try await server.albums(byArtist: id, offset: offset, limit: limit)
    }
    public func artist(_ id: ItemID) async throws -> Artist { try await server.artist(id) }
    public func tracks(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        try await server.tracks(byArtist: id, offset: offset, limit: limit)
    }
    public func similarArtists(to id: ItemID, limit: Int) async throws -> [Artist] {
        try await server.similarArtists(to: id, limit: limit)
    }
    public func search(_ text: String, limit: Int) async throws -> SearchResults {
        try await server.search(text, limit: limit)
    }
    public func genres(offset: Int, limit: Int) async throws -> Page<Genre> {
        try await server.genres(offset: offset, limit: limit)
    }
    public func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        try await server.albums(inGenre: id, offset: offset, limit: limit)
    }
    public func playlists(sortedBy order: PlaylistOrder, offset: Int, limit: Int) async throws -> Page<Playlist> {
        try await server.playlists(sortedBy: order, offset: offset, limit: limit)
    }
    public func createPlaylist(named name: String) async throws { try await server.createPlaylist(named: name) }
    public func options(ofPlaylist id: ItemID) async throws -> PlaylistOptions? {
        try await server.options(ofPlaylist: id)
    }
    public func updatePlaylist(_ id: ItemID, name: String, isPublic: Bool) async throws {
        try await server.updatePlaylist(id, name: name, isPublic: isPublic)
    }
    public func setArtwork(_ jpeg: Data, ofPlaylist id: ItemID) async throws {
        try await server.setArtwork(jpeg, ofPlaylist: id)
    }
    public func add(_ item: ItemID, toPlaylist id: ItemID) async throws { try await server.add(item, toPlaylist: id) }
    public func setFavorite(_ isFavorite: Bool, for id: ItemID) async throws {
        try await server.setFavorite(isFavorite, for: id)
    }
    public func artworkURL(for artwork: Artwork, pixels: Int) -> URL { server.artworkURL(for: artwork, pixels: pixels) }
    public func streamURL(for track: ItemID, quality: StreamingQuality) -> URL {
        server.streamURL(for: track, quality: quality)
    }
    public func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest {
        server.downloadRequest(for: track, quality: quality)
    }
    public func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] {
        try await server.similarTracks(to: track, limit: limit)
    }
    public func report(_ report: PlaybackReport) async throws { try await server.report(report) }
}
