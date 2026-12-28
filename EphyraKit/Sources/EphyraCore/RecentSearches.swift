import Foundation
import Observation

/// Something that a search can find.
public enum SearchItem: Hashable, Codable, Identifiable, Sendable {
    case artist(Artist)
    case album(Album)
    case track(Track)
    case playlist(Playlist)

    public var id: ItemID {
        switch self {
        case .artist(let artist): artist.id
        case .album(let album): album.id
        case .track(let track): track.id
        case .playlist(let playlist): playlist.id
        }
    }
}

/// The search results that someone opened or played last, newest first.
@MainActor @Observable
public final class RecentSearches {
    public private(set) var items: [SearchItem]

    private let file: URL
    static let limit = 10

    /// Starts with what `file` holds from last time.
    public init(file: URL) {
        self.file = file
        items = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([SearchItem].self, from: $0) } ?? []
    }

    /// Moves an item that is already there to the top.
    public func add(_ item: SearchItem) {
        items = Array(([item] + items.filter { $0.id != item.id }).prefix(Self.limit))
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }

    public func clear() {
        items = []
        try? FileManager.default.removeItem(at: file)
    }
}
