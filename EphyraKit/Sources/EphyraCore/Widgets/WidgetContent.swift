import Foundation

/// What the widgets show. The app writes it down, because the widgets cannot ask the server themselves.
public struct WidgetContent: Codable, Equatable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        public var music: WidgetMusic
        public var title: String
        public var subtitle: String?
        public var artwork: Artwork?

        public init(music: WidgetMusic, title: String, subtitle: String? = nil, artwork: Artwork? = nil) {
            self.music = music
            self.title = title
            self.subtitle = subtitle
            self.artwork = artwork
        }

        public init(_ album: Album) {
            self.init(
                music: WidgetMusic(album: album.id), title: album.title, subtitle: album.artist, artwork: album.artwork
            )
        }
    }

    public let account: Account.ID
    /// The current song, or else what was played last. Nil if nothing was ever played.
    public private(set) var featured: Item?
    public private(set) var isPlaying = false
    /// Albums, the last one played first. Can include the one of `featured`.
    private var albums: [Item] = []

    /// One more than the largest widget shows, because `recent` leaves one out.
    static let limit = 7

    public init(account: Account.ID) {
        self.account = account
    }

    /// The albums played before the featured music.
    public var recent: [Item] {
        albums.filter { $0.music.album != featured?.music.album }
    }

    public var artworks: Set<Artwork> {
        Set(([featured].compactMap(\.self) + albums).compactMap(\.artwork))
    }

    /// - Parameter track: The current one. Without it, the last one stays, as music to go back to.
    public mutating func update(track: Track?, isPlaying: Bool) {
        self.isPlaying = track != nil && isPlaying
        guard let track else { return }
        featured = Item(
            music: WidgetMusic(album: track.albumID, track: track.id), title: track.title, subtitle: track.artist,
            artwork: track.artwork
        )
        guard let album = track.albumID, albums.first?.music.album != album else { return }
        let known = albums.first { $0.music.album == album }
        guard let item = known ?? track.albumTitle.map({
            Item(
                music: WidgetMusic(album: album), title: $0, subtitle: track.albumArtist ?? track.artist,
                artwork: track.artwork
            )
        }) else { return }
        albums.removeAll { $0.music.album == album }
        albums.insert(item, at: 0)
        albums = Array(albums.prefix(Self.limit))
    }

    /// - Parameters:
    ///   - played: What the server says was played, on any device. The last one comes first.
    ///   - hasCurrent: Whether the featured song is still in the player, and so has to stay.
    public mutating func update(albums played: [Album], hasCurrent: Bool) {
        albums = played.prefix(Self.limit).map(Item.init)
        // The song is more telling than its album.
        guard !hasCurrent, featured == nil || featured?.music.album != albums.first?.music.album else { return }
        featured = albums.first
    }
}

/// Something to play from a widget.
public struct WidgetMusic: Codable, Hashable, Sendable {
    public var album: ItemID?
    /// Where to start in the album, or a song without one.
    public var track: ItemID?

    public init(album: ItemID? = nil, track: ItemID? = nil) {
        self.album = album
        self.track = track
    }
}

/// What a button in a widget does. It travels to the app as a URL.
public enum WidgetAction: Equatable, Sendable {
    case play(WidgetMusic)
    case pause

    private static let scheme = "ephyra"

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .pause:
            components.host = "pause"
        case .play(let music):
            components.host = "play"
            components.queryItems = [
                URLQueryItem(name: "server", value: (music.album ?? music.track)?.serverID),
                URLQueryItem(name: "album", value: music.album?.itemID),
                URLQueryItem(name: "track", value: music.track?.itemID),
            ].filter { $0.value != nil }
        }
        return components.url!
    }

    public init?(url: URL) {
        guard url.scheme == Self.scheme, let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        switch components.host {
        case "pause":
            self = .pause
        case "play":
            func value(_ name: String) -> String? { components.queryItems?.first { $0.name == name }?.value }
            guard let server = value("server") else { return nil }
            let music = WidgetMusic(
                album: value("album").map { ItemID(serverID: server, itemID: $0) },
                track: value("track").map { ItemID(serverID: server, itemID: $0) }
            )
            guard music.album != nil || music.track != nil else { return nil }
            self = .play(music)
        default:
            return nil
        }
    }
}
