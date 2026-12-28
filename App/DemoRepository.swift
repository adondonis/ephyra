#if DEBUG
import EphyraCore
import Foundation

/// Made-up music for the screenshots that CI takes. Launch with `-demo` to use it.
struct DemoRepository: MusicRepository {
    static let isEnabled = ProcessInfo.processInfo.arguments.contains("-demo")

    private static let names = [
        "Paper Lanterns", "Northbound", "Slow Tide", "Glass Garden", "Second Winter",
        "A Rather Long Album Title That Does Not Fit", "Ember", "Quiet Machines",
    ]

    private func id(_ name: String) -> ItemID {
        ItemID(serverID: "demo", itemID: name)
    }

    private var allAlbums: [Album] {
        Self.names.map { Album(id: id($0), title: $0, artist: "The Examples", year: 2026, isFavorite: false) }
    }

    private var allTracks: [Track] {
        Self.names.enumerated().map { index, name in
            Track(
                id: id("track \(name)"), title: "Song \(index + 1)", artist: "The Examples", albumID: id(name),
                duration: .seconds(200 + index), isFavorite: true, playCount: 10 - index
            )
        }
    }

    func recentlyPlayedTracks(limit: Int) async throws -> [Track] { allTracks }
    func mostPlayedTracks(limit: Int) async throws -> [Track] { allTracks.reversed() }
    func recentlyAddedAlbums(limit: Int) async throws -> [Album] { allAlbums.reversed() }
    func albums(_ ids: [ItemID]) async throws -> [Album] {
        ids.compactMap { id in allAlbums.first { $0.id == id } }
    }
    func playlists(offset: Int, limit: Int) async throws -> Page<Playlist> {
        Page(items: [Playlist(id: id("mix"), title: "Evening Mix", trackCount: 12)], nextOffset: nil)
    }
    func favoriteAlbums(offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: Array(allAlbums.prefix(3)), nextOffset: nil)
    }
    func favoriteTracks(offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: Array(allTracks.prefix(3)), nextOffset: nil)
    }
    func tracks(inAlbum id: ItemID) async throws -> [Track] { allTracks }
    func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: allTracks, nextOffset: nil)
    }
    func artworkURL(for artwork: Artwork, pixels: Int) -> URL { URL(filePath: "/") }
}
#endif
