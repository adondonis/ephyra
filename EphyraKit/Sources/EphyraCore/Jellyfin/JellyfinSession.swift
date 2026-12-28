import Foundation

/// One signed-in account's view of its server.
public struct JellyfinSession: Sendable {
    public let account: Account
    let http: HTTP

    public init(account: Account, token: String, identity: ClientIdentity) {
        self.init(
            account: account,
            http: HTTP(baseURL: account.server.url, identity: identity, token: token)
        )
    }

    /// Lets tests reach a local server without HTTPS.
    init(account: Account, http: HTTP) {
        self.account = account
        self.http = http
    }

    /// The tag of the user's current profile picture, or nil without one.
    func imageTag() async throws -> String? {
        struct User: Decodable {
            let primaryImageTag: String?
        }
        let user: User = try await http.get("Users/Me")
        return user.primaryImageTag
    }

    /// Holds no credentials, and never changes its content.
    func profileImageURL(tag: String) -> URL {
        http.url("UserImage", query: ["userId": account.id.userID, "tag": tag])
    }

    /// Revokes the token on the server.
    public func signOut() async throws {
        try await http.send("POST", "Sessions/Logout")
    }
}

extension JellyfinSession: MusicRepository {
    public func recentlyPlayedTracks(limit: Int) async throws -> [Track] {
        try await playedTracks(sortedBy: "DatePlayed", limit: limit)
    }

    public func mostPlayedTracks(limit: Int) async throws -> [Track] {
        try await playedTracks(sortedBy: "PlayCount", limit: limit)
    }

    public func recentlyAddedAlbums(limit: Int) async throws -> [Album] {
        // Not `Items/Latest`: that leaves out played albums when the first library does not hold music.
        try await items([
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview",
            "sortBy": "DateCreated,SortName",
            "sortOrder": "Descending,Ascending",
        ], limit: limit) { $0.album(serverID: $1) }.items
    }

    public func albums(_ ids: [ItemID]) async throws -> [Album] {
        guard !ids.isEmpty else { return [] }
        let albums = try await items([
            "ids": ids.map(\.itemID).joined(separator: ","),
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview",
        ]) { $0.album(serverID: $1) }.items
        let byID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    public func items(_ ids: [ItemID]) async throws -> [SearchItem] {
        let onServer = ids.filter { !$0.isFavorites }
        var found: [SearchItem] = []
        // Without any ids, the server would list everything.
        if !onServer.isEmpty {
            found = try await items([
                "ids": onServer.map(\.itemID).joined(separator: ","),
                "includeItemTypes": "MusicAlbum,Playlist,Audio",
                "fields": "Genres,Overview,ChildCount",
            ]) { item, serverID in
                item.album(serverID: serverID).map(SearchItem.album)
                    ?? item.playlist(serverID: serverID).map(SearchItem.playlist)
                    ?? item.track(serverID: serverID).map(SearchItem.track)
            }.items
        }
        if onServer.count < ids.count { found.append(.playlist(try await favoriteSongs())) }
        return found
    }

    public func otherAlbums(byArtistOf album: Album, limit: Int) async throws -> [Album] {
        // Compilations have nothing in common but this name.
        guard let artist = album.artistID, album.artist?.lowercased() != "various artists" else { return [] }
        return try await items([
            "albumArtistIds": artist.itemID,
            "excludeItemIds": album.id.itemID,
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview",
            "sortBy": "ProductionYear,SortName",
            "sortOrder": "Descending,Ascending",
        ], limit: limit) { $0.album(serverID: $1) }.items
    }

    public func artists(offset: Int, limit: Int) async throws -> Page<Artist> {
        try await artists(matching: nil, offset: offset, limit: limit)
    }

    public func albums(offset: Int, limit: Int) async throws -> Page<Album> {
        try await albums(matching: nil, offset: offset, limit: limit)
    }

    public func tracks(offset: Int, limit: Int) async throws -> Page<Track> {
        try await tracks(matching: nil, offset: offset, limit: limit)
    }

    public func playlists(offset: Int, limit: Int) async throws -> Page<Playlist> {
        async let favorites = offset == 0 ? favoriteSongs() : nil
        var page = try await playlists(matching: nil, offset: offset, limit: limit)
        if let favorites = try await favorites, favorites.trackCount != 0 { page.items.insert(favorites, at: 0) }
        return page
    }

    public func genres(offset: Int, limit: Int) async throws -> Page<Genre> {
        // Not `Genres`: across all libraries, that leaves out the ones for music.
        return page(try await http.get("MusicGenres", query: [
            "userId": account.id.userID,
            "includeItemTypes": "MusicAlbum",
            "sortBy": "SortName",
            "startIndex": String(offset),
            "limit": String(limit),
        ]), offset: offset) { $0.genre(serverID: $1) }
    }

    public func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        try await items([
            "genreIds": id.itemID,
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview",
            "sortBy": "SortName",
        ], offset: offset, limit: limit) { $0.album(serverID: $1) }
    }

    public func albums(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        try await items([
            "albumArtistIds": id.itemID,
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview",
            "sortBy": "ProductionYear,PremiereDate,SortName",
            "sortOrder": "Descending,Descending,Ascending",
        ], offset: offset, limit: limit) { $0.album(serverID: $1) }
    }

    public func artist(_ id: ItemID) async throws -> Artist {
        let item: ItemResponse = try await http.get("Items/\(id.itemID)", query: ["userId": account.id.userID])
        guard let artist = item.artist(serverID: id.serverID) else { throw JellyfinError.unexpectedResponse }
        return artist
    }

    public func tracks(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        try await items([
            "artistIds": id.itemID,
            "includeItemTypes": "Audio",
            "sortBy": "PlayCount,Name",
            "sortOrder": "Descending,Ascending",
        ], offset: offset, limit: limit) { $0.track(serverID: $1) }
    }

    public func similarArtists(to id: ItemID, limit: Int) async throws -> [Artist] {
        let response: ItemsResponse = try await http.get("Artists/\(id.itemID)/Similar", query: [
            "userId": account.id.userID,
            "limit": String(limit),
        ])
        return response.items.compactMap { $0.artist(serverID: account.id.serverID) }
    }

    public func search(_ text: String, limit: Int) async throws -> SearchResults {
        async let artists = artists(matching: text, offset: 0, limit: limit)
        async let albums = albums(matching: text, offset: 0, limit: limit)
        async let tracks = tracks(matching: text, offset: 0, limit: limit)
        async let playlists = playlists(matching: text, offset: 0, limit: limit)
        async let favorites = favoriteSongs()
        var results = try await SearchResults(
            artists: artists.items, albums: albums.items, tracks: tracks.items, playlists: playlists.items
        )
        // The server does not know this one as a playlist.
        let songs = try await favorites
        if songs.trackCount != 0, songs.title.localizedCaseInsensitiveContains(text) {
            results.playlists.insert(songs, at: 0)
        }
        return results
    }

    // Without a text to match, these list everything.

    private func artists(matching text: String?, offset: Int, limit: Int) async throws -> Page<Artist> {
        var query = [
            "userId": account.id.userID,
            "sortBy": "SortName",
            "startIndex": String(offset),
            "limit": String(limit),
        ]
        query["searchTerm"] = text
        return page(try await http.get("Artists/AlbumArtists", query: query), offset: offset) { $0.artist(serverID: $1) }
    }

    private func albums(matching text: String?, offset: Int, limit: Int) async throws -> Page<Album> {
        var query = ["includeItemTypes": "MusicAlbum", "fields": "Genres,Overview", "sortBy": "SortName"]
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit) { $0.album(serverID: $1) }
    }

    private func tracks(matching text: String?, offset: Int, limit: Int) async throws -> Page<Track> {
        // The sort name of a song begins with its track number.
        var query = ["includeItemTypes": "Audio", "sortBy": "Name"]
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit) { $0.track(serverID: $1) }
    }

    private func playlists(matching text: String?, offset: Int, limit: Int) async throws -> Page<Playlist> {
        var query = [
            "includeItemTypes": "Playlist", "mediaTypes": "Audio", "fields": "ChildCount", "sortBy": "SortName",
        ]
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit) { $0.playlist(serverID: $1) }
    }

    /// Possibly empty.
    private func favoriteSongs() async throws -> Playlist {
        let response: ItemsResponse = try await http.get("Items", query: [
            "userId": account.id.userID,
            "recursive": "true",
            "includeItemTypes": "Audio",
            "filters": "IsFavorite",
            "limit": "1", // Only the count matters.
        ])
        return .favorites(serverID: account.id.serverID, trackCount: response.totalRecordCount)
    }

    public func tracks(inAlbum id: ItemID) async throws -> [Track] {
        let tracks = try await items([
            "parentId": id.itemID,
            "includeItemTypes": "Audio",
            "fields": "MediaSources",
            "sortBy": "ParentIndexNumber,IndexNumber,SortName",
        ]) { $0.track(serverID: $1) }.items
        return Self.inAlbumOrder(tracks)
    }

    /// The server puts tracks without a disc number before disc 1. They belong on it.
    static func inAlbumOrder(_ tracks: [Track]) -> [Track] {
        tracks.enumerated()
            .sorted {
                ($0.element.discNumber ?? 1, $0.element.trackNumber ?? 0, $0.offset)
                    < ($1.element.discNumber ?? 1, $1.element.trackNumber ?? 0, $1.offset)
            }
            .map(\.element)
    }

    public func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        if id.isFavorites {
            return try await items([
                "includeItemTypes": "Audio",
                "filters": "IsFavorite",
                "sortBy": "Name",
            ], offset: offset, limit: limit) { $0.track(serverID: $1) }
        }
        let response: ItemsResponse = try await http.get("Playlists/\(id.itemID)/Items", query: [
            "userId": account.id.userID,
            "startIndex": String(offset),
            "limit": String(limit),
        ])
        return page(response, offset: offset) { $0.track(serverID: $1) }
    }

    public func add(_ item: ItemID, toPlaylist id: ItemID) async throws {
        try await http.send("POST", "Playlists/\(id.itemID)/Items", query: [
            "ids": item.itemID, // The server takes an album apart itself.
            "userId": account.id.userID,
        ])
    }

    public func details(ofTrack id: ItemID) async throws -> TrackDetails {
        let item: ItemResponse = try await http.get("Items/\(id.itemID)", query: ["userId": account.id.userID])
        return item.details(serverID: account.id.serverID)
    }

    public func lyrics(for track: ItemID) async throws -> [LyricLine] {
        struct Response: Decodable {
            struct Line: Decodable {
                /// A word, by its place in the text.
                struct Cue: Decodable {
                    let position: Int
                    let endPosition: Int
                    let start: Int64?
                    let end: Int64?
                }
                let text: String?
                let start: Int64?
                let cues: [Cue]?
            }
            let lyrics: [Line]
        }
        do {
            let response: Response = try await http.get("Audio/\(track.itemID)/Lyrics")
            // One tick is 100 nanoseconds.
            let seconds = { (ticks: Int64) in Double(ticks) / 10_000_000 }
            return response.lyrics.map { line in
                let text = line.text ?? ""
                let words = (line.cues ?? []).compactMap { cue -> LyricWord? in
                    guard let start = cue.start, cue.position >= 0, cue.position < cue.endPosition,
                          cue.endPosition <= text.utf16.count else { return nil }
                    let from = String.Index(utf16Offset: cue.position, in: text)
                    let to = String.Index(utf16Offset: cue.endPosition, in: text)
                    return LyricWord(
                        text: String(text[from..<to]), start: seconds(start), end: seconds(cue.end ?? start)
                    )
                }
                // Words that leave out part of the line are of no use.
                let isWhole = words.map(\.text).joined() == text
                return LyricLine(text: text, start: line.start.map(seconds), words: isWhole ? words : [])
            }.completed()
        } catch JellyfinError.http(status: 404) {
            return []
        }
    }

    public func setFavorite(_ isFavorite: Bool, for id: ItemID) async throws {
        try await http.send(
            isFavorite ? "POST" : "DELETE", "UserFavoriteItems/\(id.itemID)", query: ["userId": account.id.userID]
        )
    }

    public func artworkURL(for artwork: Artwork, pixels: Int) -> URL {
        http.url("Items/\(artwork.itemID.itemID)/Images/Primary", query: [
            "fillWidth": String(pixels),
            "fillHeight": String(pixels),
            "quality": "90",
            "tag": artwork.tag,
        ])
    }

    private func playedTracks(sortedBy order: String, limit: Int) async throws -> [Track] {
        try await items([
            "includeItemTypes": "Audio",
            "filters": "IsPlayed",
            "sortBy": order,
            "sortOrder": "Descending",
        ], limit: limit) { $0.track(serverID: $1) }.items
    }

    /// Searches every library the user can see. Without a limit, the server returns everything.
    private func items<Item>(
        _ query: [String: String], offset: Int = 0, limit: Int? = nil,
        transform: (ItemResponse, String) -> Item?
    ) async throws -> Page<Item> {
        var query = query
        query["userId"] = account.id.userID
        query["recursive"] = "true"
        query["startIndex"] = String(offset)
        query["limit"] = limit.map(String.init)
        return page(try await http.get("Items", query: query), offset: offset, transform: transform)
    }

    private func page<Item>(
        _ response: ItemsResponse, offset: Int, transform: (ItemResponse, String) -> Item?
    ) -> Page<Item> {
        // Count what the server sent, not what was kept, or the next page would overlap this one.
        let end = offset + response.items.count
        let hasMore = !response.items.isEmpty && end < response.totalRecordCount
        return Page(
            items: response.items.compactMap { transform($0, account.id.serverID) },
            nextOffset: hasMore ? end : nil
        )
    }
}

extension JellyfinSession: PlaybackSource {
    public func streamURL(for track: ItemID) -> URL {
        http.url("Audio/\(track.itemID)/universal", query: [
            "userId": account.id.userID,
            "deviceId": http.identity.deviceID,
            // What iOS plays as is. The server converts everything else, such as Opus and Ogg Vorbis.
            "container": "mp3,aac,m4a|aac,m4a|alac,m4b|aac,flac,wav,aiff",
            "maxStreamingBitrate": "999999999",
            "transcodingProtocol": "hls",
            "transcodingContainer": "ts",
            "audioCodec": "aac",
            "audioBitRate": "256000",
            // The system player cannot send an authorization header.
            "ApiKey": http.token ?? "",
        ])
    }

    public func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] {
        let response: ItemsResponse = try await http.get("Items/\(track.itemID)/InstantMix", query: [
            "userId": account.id.userID,
            "limit": String(limit),
        ])
        return response.items.compactMap { $0.track(serverID: account.id.serverID) }
    }

    public func report(_ report: PlaybackReport) async throws {
        struct Body: Encodable {
            let itemId: String
            /// Differs from the id of the stream, or a stop report would end a conversion that is still playing.
            let playSessionId: String
            let positionTicks: Int64
            let isPaused: Bool
            let canSeek = true
            var eventName: String?
            var failed: Bool?
        }
        let path = switch report.event {
        case .started: "Sessions/Playing"
        case .progress: "Sessions/Playing/Progress"
        case .played, .ended: "Sessions/Playing/Stopped"
        }
        var body = Body(
            itemId: report.track.itemID, playSessionId: report.sessionID,
            // One tick is 100 nanoseconds.
            positionTicks: Int64(report.position * 10_000_000), isPaused: report.isPaused
        )
        if report.event == .progress { body.eventName = report.isPaused ? "pause" : "unpause" }
        // Keeps the server and its plugins from counting the track again.
        if report.event == .ended { body.failed = true }
        try await http.send("POST", path, body: body)
    }
}
