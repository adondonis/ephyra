import Foundation
import Observation

/// In the order Home shows them.
public enum HomeSection: String, CaseIterable, Codable, Identifiable, Sendable {
    case recentlyPlayed, recentlyAdded, mostPlayed, playlists, favorites

    public var id: Self { self }
}

public enum HomeItem: Hashable, Codable, Identifiable, Sendable {
    case album(Album)
    case track(Track)
    case playlist(Playlist)

    public var id: ItemID {
        switch self {
        case .album(let album): album.id
        case .track(let track): track.id
        case .playlist(let playlist): playlist.id
        }
    }

    public var title: String {
        switch self {
        case .album(let album): album.title
        case .track(let track): track.title
        case .playlist(let playlist): playlist.title
        }
    }

    public var artwork: Artwork? {
        switch self {
        case .album(let album): album.artwork
        case .track(let track): track.artwork
        case .playlist(let playlist): playlist.artwork
        }
    }
}

/// One section of Home. Every section loads, fails and retries on its own.
public struct Shelf {
    /// Nil until something has loaded. May be older data if `failure` is set.
    public internal(set) var items: [HomeItem]?
    public internal(set) var failure: (any Error)?
}

@MainActor @Observable
public final class HomeModel {
    private var shelves: [HomeSection: Shelf] = [:]
    /// Set once the server rejects the token. The account has to sign in again.
    public private(set) var isUnauthorized = false

    private let repository: any MusicRepository
    private let cacheFile: URL

    private static let shelfLimit = 20
    /// Albums have no play history on the server, so they are worked out from this many tracks.
    /// Most Played is therefore approximate.
    private static let trackSample = 200

    /// Starts with what `cacheFile` holds from last time.
    public init(repository: any MusicRepository, cacheFile: URL) {
        self.repository = repository
        self.cacheFile = cacheFile
        let cached = (try? Data(contentsOf: cacheFile))
            .flatMap { try? JSONDecoder().decode([String: [HomeItem]].self, from: $0) } ?? [:]
        for section in HomeSection.allCases {
            shelves[section] = Shelf(items: cached[section.rawValue])
        }
    }

    public subscript(section: HomeSection) -> Shelf {
        shelves[section] ?? Shelf()
    }

    public func refresh() async {
        await withTaskGroup { group in
            for section in HomeSection.allCases {
                group.addTask { await self.load(section) }
            }
        }
        saveCache()
    }

    public func retry(_ section: HomeSection) async {
        shelves[section]?.failure = nil
        await load(section)
        saveCache()
    }

    private func load(_ section: HomeSection) async {
        do {
            shelves[section] = Shelf(items: try await items(for: section))
        } catch JellyfinError.unauthorized {
            isUnauthorized = true
        } catch {
            // A cancelled refresh says nothing about the server.
            guard !Task.isCancelled else { return }
            shelves[section]?.failure = error
        }
    }

    private func items(for section: HomeSection) async throws -> [HomeItem] {
        let limit = Self.shelfLimit
        switch section {
        case .recentlyPlayed:
            let tracks = try await repository.recentlyPlayedTracks(limit: Self.trackSample)
            return try await repository.albums(Self.albumsByRecency(tracks, limit: limit)).map(HomeItem.album)
        case .recentlyAdded:
            return try await repository.recentlyAddedAlbums(limit: limit).map(HomeItem.album)
        case .mostPlayed:
            let tracks = try await repository.mostPlayedTracks(limit: Self.trackSample)
            return try await repository.albums(Self.albumsByPlayCount(tracks, limit: limit)).map(HomeItem.album)
        case .playlists:
            return try await repository.playlists(offset: 0, limit: limit).items.map(HomeItem.playlist)
        case .favorites:
            async let albums = repository.favoriteAlbums(offset: 0, limit: limit)
            async let tracks = repository.favoriteTracks(offset: 0, limit: limit)
            return try await albums.items.map(HomeItem.album) + tracks.items.map(HomeItem.track)
        }
    }

    /// Albums in the order their most recent track was played. `tracks` has the latest first.
    static func albumsByRecency(_ tracks: [Track], limit: Int) -> [ItemID] {
        var seen: Set<ItemID> = []
        return Array(tracks.compactMap(\.albumID).filter { seen.insert($0).inserted }.prefix(limit))
    }

    /// Albums by the total plays of their tracks. Ties keep the order of `tracks`.
    static func albumsByPlayCount(_ tracks: [Track], limit: Int) -> [ItemID] {
        var plays: [ItemID: Int] = [:]
        for track in tracks {
            if let album = track.albumID {
                plays[album, default: 0] += track.playCount
            }
        }
        return Array(
            albumsByRecency(tracks, limit: .max)
                .enumerated()
                .sorted { (plays[$0.element]!, $1.offset) > (plays[$1.element]!, $0.offset) }
                .map(\.element)
                .prefix(limit)
        )
    }

    private func saveCache() {
        // Signing out deletes the cache; a refresh that was still running must not bring it back.
        guard !Task.isCancelled else { return }
        var items: [String: [HomeItem]] = [:]
        for (section, shelf) in shelves {
            items[section.rawValue] = shelf.items
        }
        // Losing the cache only costs a slower next launch.
        try? FileManager.default.createDirectory(
            at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(items).write(to: cacheFile, options: .atomic)
    }
}
