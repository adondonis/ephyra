import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One signed-in account's view of its server.
public struct JellyfinSession: Sendable {
    public let account: Account
    let http: HTTP
    private let filter = LibraryFilter()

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
    public func musicLibraries() async throws -> [MusicLibrary] {
        let response: ItemsResponse = try await http.get("UserViews", query: ["userId": account.id.userID])
        return response.items.compactMap { $0.musicLibrary(serverID: account.id.serverID) }
    }

    public func showOnly(_ libraries: [ItemID]?) {
        filter.shown = libraries?.map(\.itemID)
    }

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
        ], isFiltered: false) { $0.album(serverID: $1) }.items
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
            ], isFiltered: false) { item, serverID in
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
        try await listArtists(matching: nil, offset: offset, limit: limit)
    }

    public func albums(sortedBy order: AlbumOrder, offset: Int, limit: Int) async throws -> Page<Album> {
        try await listAlbums(matching: nil, sortedBy: order, offset: offset, limit: limit)
    }

    public func tracks(sortedBy order: SongOrder, offset: Int, limit: Int) async throws -> Page<Track> {
        try await listTracks(matching: nil, sortedBy: order, offset: offset, limit: limit)
    }

    public func artists(matching text: String, offset: Int, limit: Int) async throws -> Page<Artist> {
        try await listArtists(matching: text, offset: offset, limit: limit)
    }

    public func albums(matching text: String, offset: Int, limit: Int) async throws -> Page<Album> {
        try await listAlbums(matching: text, offset: offset, limit: limit)
    }

    public func tracks(matching text: String, offset: Int, limit: Int) async throws -> Page<Track> {
        try await listTracks(matching: text, offset: offset, limit: limit)
    }

    public func randomTracks(limit: Int) async throws -> [Track] {
        try await items(["includeItemTypes": "Audio", "sortBy": "Random"], limit: limit) { $0.track(serverID: $1) }.items
    }

    public func playlists(sortedBy order: PlaylistOrder, offset: Int, limit: Int) async throws -> Page<Playlist> {
        async let favorites = offset == 0 ? favoriteSongs() : nil
        var page = try await playlists(matching: nil, sortedBy: order, offset: offset, limit: limit)
        if let favorites = try await favorites, favorites.trackCount != 0 { page.items.insert(favorites, at: 0) }
        return page
    }

    public func genres(offset: Int, limit: Int) async throws -> Page<Genre> {
        // Not `Genres`: across all libraries, that leaves out the ones for music.
        return try await list(
            "MusicGenres", ["includeItemTypes": "MusicAlbum", "fields": "SortName", "sortBy": "SortName"],
            offset: offset, limit: limit
        ) { $0.genre(serverID: $1) }
    }

    public func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        try await items([
            "genreIds": id.itemID,
            "includeItemTypes": "MusicAlbum",
            "fields": "Genres,Overview,SortName",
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
            "limit": String(limitBeforeFilter(limit)),
        ])
        let artists = response.items.compactMap { $0.artist(serverID: account.id.serverID) }
        guard filter.shown != nil, !artists.isEmpty else { return artists }
        // The server cannot say which library an artist is in, but it can list their albums by library.
        let shown = Set(try await items([
            "albumArtistIds": artists.map(\.id.itemID).joined(separator: ","), "includeItemTypes": "MusicAlbum",
        ]) { item, _ in item.albumArtists?.compactMap(\.name) }.items.joined())
        // By name, because an artist has an ID for each library they are in.
        return Array(artists.filter { shown.contains($0.name) }.prefix(limit))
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

    private func listArtists(matching text: String?, offset: Int, limit: Int) async throws -> Page<Artist> {
        var query = ["sortBy": "SortName"]
        query["searchTerm"] = text
        if text == nil { query["fields"] = "SortName" }
        return try await list("Artists/AlbumArtists", query, offset: offset, limit: limit) { $0.artist(serverID: $1) }
    }

    private func listAlbums(
        matching text: String?, sortedBy order: AlbumOrder = .title, offset: Int, limit: Int
    ) async throws -> Page<Album> {
        var query = ["includeItemTypes": "MusicAlbum", "fields": "Genres,Overview"]
        if text == nil { query["fields"] = "Genres,Overview,SortName" }
        switch order {
        case .title: query["sortBy"] = "SortName"
        case .artist: query["sortBy"] = "AlbumArtist,SortName"
        case .recentlyAdded:
            query["sortBy"] = "DateCreated,SortName"
            query["sortOrder"] = "Descending,Ascending"
        case .releaseDate:
            query["sortBy"] = "ProductionYear,PremiereDate,SortName"
            query["sortOrder"] = "Descending,Descending,Ascending"
        }
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit) { $0.album(serverID: $1) }
    }

    private func listTracks(
        matching text: String?, sortedBy order: SongOrder = .title, offset: Int, limit: Int
    ) async throws -> Page<Track> {
        var query = ["includeItemTypes": "Audio"]
        switch order {
        // The sort name of a song begins with its track number.
        case .title: query["sortBy"] = "Name"
        case .artist: query["sortBy"] = "AlbumArtist,Album,ParentIndexNumber,IndexNumber"
        case .recentlyAdded: query["sortBy"] = "DateCreated,Name"
        case .mostPlayed: query["sortBy"] = "PlayCount,Name"
        }
        if order == .recentlyAdded || order == .mostPlayed { query["sortOrder"] = "Descending,Ascending" }
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit) { $0.track(serverID: $1) }
    }

    private func playlists(
        matching text: String?, sortedBy order: PlaylistOrder = .name, offset: Int, limit: Int
    ) async throws -> Page<Playlist> {
        var query = ["includeItemTypes": "Playlist", "mediaTypes": "Audio", "fields": "ChildCount"]
        switch order {
        case .name: query["sortBy"] = "SortName"
        case .recentlyUpdated: query["sortBy"] = "DateLastContentAdded,SortName"
        case .recentlyCreated: query["sortBy"] = "DateCreated,SortName"
        }
        if order != .name { query["sortOrder"] = "Descending,Ascending" }
        query["searchTerm"] = text
        return try await items(query, offset: offset, limit: limit, isFiltered: false) { $0.playlist(serverID: $1) }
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
        ], isFiltered: false) { $0.track(serverID: $1) }.items
        return Self.inAlbumOrder(tracks)
    }

    public func tracks(inAlbums ids: [ItemID]) async throws -> [Track] {
        // Without any ids, the server would list everything.
        guard !ids.isEmpty else { return [] }
        let tracks = try await items([
            "albumIds": ids.map(\.itemID).joined(separator: ","),
            "includeItemTypes": "Audio",
            "sortBy": "ParentIndexNumber,IndexNumber,SortName",
        ], isFiltered: false) { $0.track(serverID: $1) }.items
        let byAlbum = Dictionary(grouping: tracks, by: \.albumID)
        return ids.flatMap { Self.inAlbumOrder(byAlbum[$0] ?? []) }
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
            ], offset: offset, limit: limit, isFiltered: false) { $0.track(serverID: $1) }
        }
        let response: ItemsResponse = try await http.get("Playlists/\(id.itemID)/Items", query: [
            "userId": account.id.userID,
            "startIndex": String(offset),
            "limit": String(limit),
        ])
        return page(response, offset: offset) { $0.track(serverID: $1) }
    }

    public func createPlaylist(named name: String) async throws {
        struct Body: Encodable {
            let name: String
            let userId: String
            let mediaType = "Audio"
            /// The server's default is to show it to everyone.
            let isPublic = false
        }
        try await http.send("POST", "Playlists", body: Body(name: name, userId: account.id.userID))
    }

    public func options(ofPlaylist id: ItemID) async throws -> PlaylistOptions? {
        struct Response: Decodable {
            struct Share: Decodable {
                let userId: String
                let canEdit: Bool
            }
            let openAccess: Bool
            let shares: [Share]
        }
        struct User: Decodable {
            struct Policy: Decodable { let isAdministrator: Bool }
            let policy: Policy
        }
        // Not a playlist for the server.
        guard !id.isFavorites else { return nil }
        async let user: User = http.get("Users/Me")
        async let isOwner = isOwner(ofPlaylist: id)
        let playlist: Response = try await http.get("Playlists/\(id.itemID)")
        let isEditor = playlist.shares.contains { $0.canEdit && $0.userId == account.id.userID }
        guard try await isOwner || isEditor else { return nil }
        // Even the owner may not change the image without being an administrator.
        return PlaylistOptions(isPublic: playlist.openAccess, canChangeArtwork: try await user.policy.isAdministrator)
    }

    /// The server does not name the owner, but shows the list of people it is shared with to nobody else.
    private func isOwner(ofPlaylist id: ItemID) async throws -> Bool {
        do {
            try await http.send("GET", "Playlists/\(id.itemID)/Users")
            return true
        } catch JellyfinError.http(status: 403) {
            return false
        }
    }

    public func updatePlaylist(_ id: ItemID, name: String, isPublic: Bool) async throws {
        struct Body: Encodable {
            let name: String
            let isPublic: Bool
        }
        try await http.send("POST", "Playlists/\(id.itemID)", body: Body(name: name, isPublic: isPublic))
    }

    public func setArtwork(_ jpeg: Data, ofPlaylist id: ItemID) async throws {
        try await http.upload(jpeg, type: "image/jpeg", to: "Items/\(id.itemID)/Images/Primary")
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

    /// Without a limit, the server returns everything.
    /// - Parameter isFiltered: Off for what someone chose themselves, such as playlists, and for the pages of single
    ///   items. Those stay complete.
    private func items<Item>(
        _ query: [String: String], offset: Int = 0, limit: Int? = nil, isFiltered: Bool = true,
        transform: (ItemResponse, String) -> Item?
    ) async throws -> Page<Item> {
        var query = query
        query["recursive"] = "true"
        return try await list(
            "Items", query, offset: offset, limit: limit, isFiltered: isFiltered, transform: transform
        )
    }

    /// Covers the libraries that are shown, or without a filter every library the user can see.
    private func list<Item>(
        _ path: String, _ query: [String: String], offset: Int, limit: Int?, isFiltered: Bool = true,
        transform: (ItemResponse, String) -> Item?
    ) async throws -> Page<Item> {
        let libraries = isFiltered ? filter.shown : nil
        if let libraries, libraries.count > 1 {
            let (items, next) = try await merged(path, query, of: libraries, offset: offset, limit: limit)
            return Page(items: items.compactMap { transform($0, account.id.serverID) }, nextOffset: next)
        }
        let response = try await part(path, query, of: libraries?.first, offset: offset, limit: limit)
        return page(response, offset: offset, transform: transform)
    }

    /// - Parameter library: Nil for all.
    private func part(
        _ path: String, _ query: [String: String], of library: String?, offset: Int, limit: Int?
    ) async throws -> ItemsResponse {
        var query = query
        query["userId"] = account.id.userID
        query["startIndex"] = String(offset)
        query["limit"] = limit.map(String.init)
        if let library { query["parentId"] = library }
        return try await http.get(path, query: query)
    }

    private func merged(
        _ path: String, _ query: [String: String], of libraries: [String], offset: Int, limit: Int?
    ) async throws -> (items: [ItemResponse], nextOffset: Int?) {
        let known = offset == 0 ? LibraryFilter.Cursor(starts: libraries.map { _ in 0 })
            : filter.cursor(for: .init(path: path, query: query, offset: offset), in: libraries)
        guard let cursor = known else {
            // The page before is not known any more. Where this one starts follows from everything before it.
            let (items, next) = try await merged(path, query, of: libraries, offset: 0, limit: limit.map { offset + $0 })
            return (Array(items.dropFirst(offset)), next)
        }
        var request = query
        request["fields"] = [query["fields"], "SortName,DateCreated"].compactMap(\.self).joined(separator: ",")
        let parts = try await withThrowingTaskGroup(of: (Int, LibraryMerge.Part).self) { [request] group in
            for (index, library) in libraries.enumerated() {
                group.addTask {
                    let start = cursor.starts[index]
                    let response = try await part(path, request, of: library, offset: start, limit: limit)
                    return (index, .init(items: response.items, start: start, total: response.totalRecordCount))
                }
            }
            var parts: [Int: LibraryMerge.Part] = [:]
            for try await (index, part) in group { parts[index] = part }
            return libraries.indices.compactMap { parts[$0] }
        }
        let merge = LibraryMerge(parts, query: query, cursor: cursor, limit: limit)
        guard let next = merge.next else { return (merge.items, nil) }
        let nextOffset = offset + merge.items.count
        filter.save(next, for: .init(path: path, query: query, offset: nextOffset), in: libraries)
        return (merge.items, nextOffset)
    }

    /// Asks for more where some of it may have to be left out.
    private func limitBeforeFilter(_ limit: Int) -> Int { filter.shown == nil ? limit : limit * 3 }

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
    public func streamURL(for track: ItemID, quality: StreamingQuality) -> URL {
        var query = audioQuery(quality)
        query["deviceId"] = http.identity.deviceID
        query["transcodingProtocol"] = "hls"
        query["transcodingContainer"] = "ts"
        // The system player cannot send an authorization header.
        query["ApiKey"] = http.token ?? ""
        return http.url("Audio/\(track.itemID)/universal", query: query)
    }

    public func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest {
        var query = audioQuery(quality)
        // Another device, so that the server does not mistake this for the song that is playing.
        query["deviceId"] = "\(http.identity.deviceID)-downloads"
        query["transcodingProtocol"] = "http"
        query["transcodingContainer"] = "m4a"
        var request = URLRequest(url: http.url("Audio/\(track.itemID)/universal", query: query))
        request.setValue(http.identity.authorizationHeader(token: http.token), forHTTPHeaderField: "Authorization")
        return request
    }

    private func audioQuery(_ quality: StreamingQuality) -> [String: String] {
        [
            "userId": account.id.userID,
            // What iOS plays as is. The server converts everything else, such as Opus and Ogg Vorbis.
            "container": "mp3,aac,m4a|aac,m4a|alac,m4b|aac,flac,wav,aiff",
            "maxStreamingBitrate": String(quality.highestUnconverted ?? 999_999_999),
            "audioCodec": "aac",
            "audioBitRate": String(quality.limit ?? 256_000),
        ]
    }

    public func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] {
        let response: ItemsResponse = try await http.get("Items/\(track.itemID)/InstantMix", query: [
            "userId": account.id.userID,
            "limit": String(limitBeforeFilter(limit)),
        ])
        let tracks = response.items.compactMap { $0.track(serverID: account.id.serverID) }
        let albums = Set(tracks.compactMap(\.albumID?.itemID))
        guard filter.shown != nil, !albums.isEmpty else { return tracks }
        // This always mixes all libraries. The songs of an album can be listed by library, though.
        let shown = Set(try await items([
            "albumIds": albums.sorted().joined(separator: ","), "includeItemTypes": "Audio",
        ]) { item, _ in item.id }.items)
        return Array(tracks.filter { shown.contains($0.id.itemID) }.prefix(limit))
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
