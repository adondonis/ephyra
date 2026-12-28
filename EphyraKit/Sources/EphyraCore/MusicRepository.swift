import Foundation

/// Where views get their music. Downloads can later provide a second implementation.
public protocol MusicRepository: Sendable {
    /// Most recently played first. Albums have no play history of their own on the server.
    func recentlyPlayedTracks(limit: Int) async throws -> [Track]
    /// Highest play count first.
    func mostPlayedTracks(limit: Int) async throws -> [Track]
    func recentlyAddedAlbums(limit: Int) async throws -> [Album]
    /// In the order given. Albums that no longer exist are left out.
    func albums(_ ids: [ItemID]) async throws -> [Album]
    func playlists(offset: Int, limit: Int) async throws -> Page<Playlist>
    func favoriteAlbums(offset: Int, limit: Int) async throws -> Page<Album>
    func favoriteTracks(offset: Int, limit: Int) async throws -> Page<Track>
    /// Ordered by disc, then track number.
    func tracks(inAlbum id: ItemID) async throws -> [Track]
    /// In playlist order. The same track can appear more than once.
    func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track>
    /// A square image, cropped if needed. The URL holds no credentials and never changes its content.
    func artworkURL(for artwork: Artwork, pixels: Int) -> URL
}
