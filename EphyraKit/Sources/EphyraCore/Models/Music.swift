import Foundation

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
    /// Nil when not known. Only the tracks of an album come with it.
    public var isLossless: Bool?
    /// How much louder or quieter to play it, in decibels, so that all songs sound equally loud. Nil until the server
    /// has measured it.
    public var volumeGain: Double?

    public init(
        id: ItemID, title: String, artist: String? = nil, albumID: ItemID? = nil, albumTitle: String? = nil,
        albumArtist: String? = nil, discNumber: Int? = nil, trackNumber: Int? = nil, duration: Duration? = nil,
        isFavorite: Bool, playCount: Int, artwork: Artwork? = nil, isLossless: Bool? = nil,
        volumeGain: Double? = nil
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
        self.isLossless = isLossless
        self.volumeGain = volumeGain
    }
}

public struct Album: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var title: String
    /// What the server sorts it by. Only known in lists of the library.
    public var sortName: String?
    public var artist: String?
    public var artistID: ItemID?
    public var year: Int?
    /// Nil if only the year is known.
    public var releaseDate: Date?
    /// Nil when not known yet, for example on an album made from one of its tracks.
    public var genres: [String]?
    /// A text about the album, if the server has one.
    public var overview: String?
    public var isFavorite: Bool
    public var artwork: Artwork?

    public init(
        id: ItemID, title: String, artist: String? = nil, artistID: ItemID? = nil, year: Int? = nil,
        releaseDate: Date? = nil, genres: [String]? = nil, overview: String? = nil, isFavorite: Bool, artwork: Artwork? = nil,
        sortName: String? = nil
    ) {
        self.id = id
        self.title = title
        self.sortName = sortName
        self.artist = artist
        self.artistID = artistID
        self.year = year
        self.releaseDate = releaseDate
        self.genres = genres
        self.overview = overview
        self.isFavorite = isFavorite
        self.artwork = artwork
    }
}

/// Someone with albums of their own, not only a guest on a song.
public struct Artist: Hashable, Codable, Identifiable, Sendable {
    public let id: ItemID
    public var name: String
    /// What the server sorts it by. Only known in lists of the library.
    public var sortName: String?
    public var artwork: Artwork?
    /// A text about the artist, if the server has one.
    public var overview: String?
    /// Nil when not known, for example on an artist made from one of their albums.
    public var isFavorite: Bool?

    public init(
        id: ItemID, name: String, artwork: Artwork? = nil, overview: String? = nil, isFavorite: Bool? = nil,
        sortName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.sortName = sortName
        self.artwork = artwork
        self.overview = overview
        self.isFavorite = isFavorite
    }
}

public struct Genre: Hashable, Identifiable, Sendable {
    public let id: ItemID
    public var name: String
    /// What the server sorts it by.
    public var sortName: String?

    public init(id: ItemID, name: String, sortName: String? = nil) {
        self.id = id
        self.name = name
        self.sortName = sortName
    }
}

public struct SearchResults: Hashable, Sendable {
    public var artists: [Artist]
    public var albums: [Album]
    public var tracks: [Track]
    public var playlists: [Playlist]

    public init(artists: [Artist], albums: [Album], tracks: [Track], playlists: [Playlist]) {
        self.artists = artists
        self.albums = albums
        self.tracks = tracks
        self.playlists = playlists
    }

    public var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty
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

extension Playlist {
    /// The favorite songs. The server has no playlist for them, only a mark on each song.
    public static func favorites(serverID: String, trackCount: Int) -> Playlist {
        Playlist(
            id: ItemID(serverID: serverID, itemID: ItemID.favorites), title: "Favorite Songs", trackCount: trackCount
        )
    }

    public var isFavorites: Bool { id.isFavorites }
}

extension ItemID {
    /// Not an id that a server would use.
    fileprivate static let favorites = "favorites"

    /// Whether this is the playlist of favorite songs.
    public var isFavorites: Bool { itemID == Self.favorites }
}

/// What the full player shows beyond the track itself.
public struct TrackDetails: Hashable, Codable, Sendable {
    /// Of the audio in the file on the server, in bits per second.
    public var bitrate: Int?
    /// Of the whole file, with any artwork in it.
    public var fileBitrate: Int?
    /// Whether iOS can play the file as it is.
    public var isPlayable: Bool
    public var hasLyrics: Bool
    public var isFavorite: Bool
    /// The first one, if there are several. Only their name is known, not their photo.
    public var artist: Artist?

    public init(
        bitrate: Int?, fileBitrate: Int? = nil, isPlayable: Bool = true, hasLyrics: Bool, isFavorite: Bool,
        artist: Artist? = nil
    ) {
        self.bitrate = bitrate
        self.fileBitrate = fileBitrate
        self.isPlayable = isPlayable
        self.hasLyrics = hasLyrics
        self.isFavorite = isFavorite
        self.artist = artist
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
