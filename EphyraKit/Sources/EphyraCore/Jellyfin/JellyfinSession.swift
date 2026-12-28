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
        let items: [ItemResponse] = try await http.get("Items/Latest", query: [
            "userId": account.id.userID,
            "includeItemTypes": "MusicAlbum",
            "limit": String(limit),
        ])
        return items.compactMap { $0.album(serverID: account.id.serverID) }
    }

    public func albums(_ ids: [ItemID]) async throws -> [Album] {
        guard !ids.isEmpty else { return [] }
        let albums = try await items([
            "ids": ids.map(\.itemID).joined(separator: ","),
            "includeItemTypes": "MusicAlbum",
        ]) { $0.album(serverID: $1) }.items
        let byID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    public func playlists(offset: Int, limit: Int) async throws -> Page<Playlist> {
        try await items([
            "includeItemTypes": "Playlist",
            "mediaTypes": "Audio",
            "fields": "ChildCount",
            "sortBy": "SortName",
        ], offset: offset, limit: limit) { $0.playlist(serverID: $1) }
    }

    public func favoriteAlbums(offset: Int, limit: Int) async throws -> Page<Album> {
        try await items([
            "includeItemTypes": "MusicAlbum",
            "filters": "IsFavorite",
            "sortBy": "SortName",
        ], offset: offset, limit: limit) { $0.album(serverID: $1) }
    }

    public func favoriteTracks(offset: Int, limit: Int) async throws -> Page<Track> {
        try await items([
            "includeItemTypes": "Audio",
            "filters": "IsFavorite",
            "sortBy": "SortName",
        ], offset: offset, limit: limit) { $0.track(serverID: $1) }
    }

    public func tracks(inAlbum id: ItemID) async throws -> [Track] {
        try await items([
            "parentId": id.itemID,
            "includeItemTypes": "Audio",
            "sortBy": "ParentIndexNumber,IndexNumber,SortName",
        ]) { $0.track(serverID: $1) }.items
    }

    public func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        let response: ItemsResponse = try await http.get("Playlists/\(id.itemID)/Items", query: [
            "userId": account.id.userID,
            "startIndex": String(offset),
            "limit": String(limit),
        ])
        return page(response, offset: offset) { $0.track(serverID: $1) }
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
