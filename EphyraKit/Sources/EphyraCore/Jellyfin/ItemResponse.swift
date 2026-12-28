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
    }

    let id: String
    let type: String
    let name: String?
    let artists: [String]?
    let album: String?
    let albumId: String?
    let albumArtist: String?
    let albumPrimaryImageTag: String?
    let imageTags: ImageTags?
    let indexNumber: Int?
    let parentIndexNumber: Int?
    let productionYear: Int?
    let runTimeTicks: Int64?
    let childCount: Int?
    let userData: UserData?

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
            }
        )
    }

    func album(serverID: String) -> Album? {
        guard type == "MusicAlbum" else { return nil }
        return Album(
            id: ItemID(serverID: serverID, itemID: id),
            title: name ?? "",
            artist: albumArtist,
            year: productionYear,
            isFavorite: userData?.isFavorite ?? false,
            artwork: artwork(serverID: serverID)
        )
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
