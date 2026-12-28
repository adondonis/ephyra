import Foundation

/// How a playlist's page lists its songs.
public enum TrackOrder: String, CaseIterable, Sendable {
    /// As on the server.
    case playlist
    /// Backwards, because a playlist grows at its end. The server does not say when a song was added.
    case recentlyAdded
    case title, artist, album

    public func sorted(_ tracks: [Track]) -> [Track] {
        switch self {
        case .playlist: tracks
        case .recentlyAdded: tracks.reversed()
        case .title: sorted(tracks) { [.text($0.title)] }
        case .artist: sorted(tracks) { [.text($0.artist)] + Self.placeOnAlbum($0) }
        case .album: sorted(tracks, by: Self.placeOnAlbum)
        }
    }

    private enum Key {
        case text(String?), number(Int)
    }

    private static func placeOnAlbum(_ track: Track) -> [Key] {
        [.text(track.albumTitle), .number(track.discNumber ?? 1), .number(track.trackNumber ?? 0)]
    }

    private func sorted(_ tracks: [Track], by keys: (Track) -> [Key]) -> [Track] {
        tracks.enumerated().map { (offset: $0, track: $1, keys: keys($1)) }
            .sorted { a, b in
                for (a, b) in zip(a.keys, b.keys) {
                    let result = Self.compare(a, b)
                    if result != .orderedSame { return result == .orderedAscending }
                }
                // Otherwise as in the playlist.
                return a.offset < b.offset
            }
            .map(\.track)
    }

    private static func compare(_ a: Key, _ b: Key) -> ComparisonResult {
        switch (a, b) {
        case (.number(let a), .number(let b)): a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
        // Not `localizedStandardCompare`, which tells "beta" from "Beta" and so would split an artist's albums.
        case (.text(let a?), .text(let b?)): a.compare(b, options: [.caseInsensitive, .numeric], locale: .current)
        // What is not known comes last.
        case (.text(nil), .text(_?)): .orderedDescending
        case (.text(_?), .text(nil)): .orderedAscending
        default: .orderedSame
        }
    }
}

extension MusicRepository {
    /// The whole playlist, in its own order.
    public func allTracks(inPlaylist id: ItemID) async throws -> [Track] {
        var tracks: [Track] = [], offset: Int? = 0
        while let start = offset {
            let page = try await self.tracks(inPlaylist: id, offset: start, limit: 200)
            try Task.checkCancellation()
            tracks += page.items
            offset = page.nextOffset
        }
        return tracks
    }
}
