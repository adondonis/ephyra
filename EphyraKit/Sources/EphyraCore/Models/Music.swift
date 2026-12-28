/// An image on the server. The tag changes whenever the image does, so it works as a cache key.
public struct Artwork: Hashable, Codable, Sendable {
    public let itemID: ItemID
    public let tag: String

    public init(itemID: ItemID, tag: String) {
        self.itemID = itemID
        self.tag = tag
    }
}

public struct Track: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var title: String
    public var artist: String?
    public var albumID: ItemID?
    public var albumTitle: String?
    public var albumArtist: String?
    public var discNumber: Int?
    public var trackNumber: Int?
    public var duration: Duration?
    public var isFavorite: Bool
    public var playCount: Int
    public var artwork: Artwork?

    public init(
        id: ItemID, title: String, artist: String? = nil, albumID: ItemID? = nil, albumTitle: String? = nil,
        albumArtist: String? = nil, discNumber: Int? = nil, trackNumber: Int? = nil, duration: Duration? = nil,
        isFavorite: Bool, playCount: Int, artwork: Artwork? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumID = albumID
        self.albumTitle = albumTitle
        self.albumArtist = albumArtist
        self.discNumber = discNumber
        self.trackNumber = trackNumber
        self.duration = duration
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.artwork = artwork
    }
}

public struct Album: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var title: String
    public var artist: String?
    public var year: Int?
    public var isFavorite: Bool
    public var artwork: Artwork?

    public init(
        id: ItemID, title: String, artist: String? = nil, year: Int? = nil, isFavorite: Bool, artwork: Artwork? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.year = year
        self.isFavorite = isFavorite
        self.artwork = artwork
    }
}

public struct Playlist: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var title: String
    public var trackCount: Int?
    public var artwork: Artwork?

    public init(id: ItemID, title: String, trackCount: Int? = nil, artwork: Artwork? = nil) {
        self.id = id
        self.title = title
        self.trackCount = trackCount
        self.artwork = artwork
    }
}

/// Part of a longer list.
public struct Page<Item: Sendable>: Sendable {
    public var items: [Item]
    /// Where the next page starts, or nil on the last page.
    public var nextOffset: Int?

    public init(items: [Item], nextOffset: Int?) {
        self.items = items
        self.nextOffset = nextOffset
    }
}
