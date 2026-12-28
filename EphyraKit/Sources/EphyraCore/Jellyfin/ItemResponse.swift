import Foundation

struct ItemsResponse: Decodable {
    let items: [ItemResponse]
    let totalRecordCount: Int
}

/// The parts of the server's `BaseItemDto` that the app uses.
struct ItemResponse: Decodable {
    struct ImageTags: Decodable {
        let primary: String?
    }

    struct UserData: Decodable {
        let playCount: Int
        let isFavorite: Bool
        let lastPlayedDate: String?
    }

    struct MediaSource: Decodable {
        struct Stream: Decodable {
            let type: String
            let bitRate: Int?
            let codec: String?

            var isLossless: Bool? {
                codec.map { codec in
                    ["flac", "alac", "wavpack", "ape", "tta"].contains(codec)
                        || codec.hasPrefix("pcm_") || codec.hasPrefix("dsd_")
                }
            }
        }

        let bitrate: Int?
        let container: String?
        let mediaStreams: [Stream]?

        var audio: Stream? { mediaStreams?.first { $0.type == "Audio" } }

        /// Has to match the containers that `streamURL` asks for.
        var isPlayable: Bool {
            guard let codec = audio?.codec else { return true }
            let containers = (container ?? "").split(separator: ",")
            return !containers.contains { ["ogg", "oga", "opus", "webm", "mka", "mkv", "matroska"].contains($0) }
                && (["mp3", "aac", "alac", "flac"].contains(codec) || codec.hasPrefix("pcm_"))
        }
    }

    struct ArtistReference: Decodable {
        let id: String
        let name: String?
    }

    let id: String
    let type: String
    let name: String?
    let sortName: String?
    let dateCreated: String?
    let collectionType: String?
    let artists: [String]?
    let artistItems: [ArtistReference]?
    let album: String?
    let albumId: String?
    let albumArtist: String?
    let albumArtists: [ArtistReference]?
    let albumPrimaryImageTag: String?
    let imageTags: ImageTags?
    let indexNumber: Int?
    let parentIndexNumber: Int?
    let productionYear: Int?
    let premiereDate: String?
    let genres: [String]?
    let overview: String?
    let runTimeTicks: Int64?
    let childCount: Int?
    let userData: UserData?
    let mediaSources: [MediaSource]?
    let hasLyrics: Bool?
    let normalizationGain: Double?

    func track(serverID: String) -> Track? {
        guard type == "Audio" else { return nil }
        let albumID = albumId.map { ItemID(serverID: serverID, itemID: $0) }
        return Track(
            id: ItemID(serverID: serverID, itemID: id),
            title: name ?? "",
            artist: artists.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } ?? albumArtist,
            albumID: albumID,
            albumTitle: album,
            albumArtist: albumArtist,
            discNumber: parentIndexNumber,
            trackNumber: indexNumber,
            // One tick is 100 nanoseconds.
            duration: runTimeTicks.map { .microseconds($0 / 10) },
            isFavorite: userData?.isFavorite ?? false,
            playCount: userData?.playCount ?? 0,
            artwork: artwork(serverID: serverID) ?? albumID.flatMap { albumID in
                albumPrimaryImageTag.map { Artwork(itemID: albumID, tag: $0) }
            },
            isLossless: mediaSources?.first?.audio?.isLossless,
            volumeGain: normalizationGain
        )
    }

    func details(serverID: String) -> TrackDetails {
        let source = mediaSources?.first
        // The bitrate of the whole file also counts embedded artwork.
        return TrackDetails(
            bitrate: source?.audio?.bitRate ?? source?.bitrate, fileBitrate: source?.bitrate,
            isPlayable: source?.isPlayable ?? true, hasLyrics: hasLyrics ?? false,
            isFavorite: userData?.isFavorite ?? false,
            artist: artistItems?.first.map {
                Artist(id: ItemID(serverID: serverID, itemID: $0.id), name: $0.name ?? "")
            }
        )
    }

    func album(serverID: String) -> Album? {
        guard type == "MusicAlbum" else { return nil }
        return Album(
            id: ItemID(serverID: serverID, itemID: id),
            title: name ?? "",
            artist: albumArtist,
            artistID: albumArtists?.first.map { ItemID(serverID: serverID, itemID: $0.id) },
            year: productionYear,
            releaseDate: releaseDate,
            genres: genres,
            overview: trimmedOverview,
            isFavorite: userData?.isFavorite ?? false,
            artwork: artwork(serverID: serverID),
            sortName: sortName
        )
    }

    func artist(serverID: String) -> Artist? {
        guard type == "MusicArtist" else { return nil }
        return Artist(
            id: ItemID(serverID: serverID, itemID: id), name: name ?? "", artwork: artwork(serverID: serverID),
            overview: trimmedOverview, isFavorite: userData?.isFavorite, sortName: sortName
        )
    }

    private var trimmedOverview: String? {
        overview.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Many files only know the year, which the server turns into January 1. Its time zone can move that to the day
    /// before, so the year has to match too.
    var releaseDate: Date? {
        guard let day = premiereDate?.prefix(10), let productionYear,
              day.hasPrefix("\(productionYear)-"), !day.hasSuffix("-01-01") else { return nil }
        return try? Date(String(day), strategy: .iso8601.year().month().day())
    }

    func musicLibrary(serverID: String) -> MusicLibrary? {
        guard collectionType == "music" else { return nil }
        return MusicLibrary(id: ItemID(serverID: serverID, itemID: id), name: name ?? "")
    }

    func genre(serverID: String) -> Genre? {
        guard type == "MusicGenre" else { return nil }
        return Genre(id: ItemID(serverID: serverID, itemID: id), name: name ?? "", sortName: sortName)
    }

    func playlist(serverID: String) -> Playlist? {
        guard type == "Playlist" else { return nil }
        return Playlist(
            id: ItemID(serverID: serverID, itemID: id),
            title: name ?? "",
            trackCount: childCount,
            artwork: artwork(serverID: serverID)
        )
    }

    private func artwork(serverID: String) -> Artwork? {
        imageTags?.primary.map { Artwork(itemID: ItemID(serverID: serverID, itemID: id), tag: $0) }
    }
}
