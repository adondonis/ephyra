@testable import EphyraCore
import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let testServer = ProcessInfo.processInfo.environment["EPHYRA_TEST_SERVER"]

/// Runs against the server and library that `Scripts/test-with-server.sh` sets up.
@Suite(.enabled(if: testServer != nil, "Run Scripts/test-with-server.sh"))
struct JellyfinServerTests {
    /// Each test uses its own device, because signing in again on one device revokes the old token.
    private let http = HTTP(
        baseURL: URL(string: testServer ?? "http://invalid")!,
        identity: ClientIdentity(
            client: "Ephyra", device: #"Zoë's "test", device"#, deviceID: UUID().uuidString, version: "0.1.0"
        )
    )

    private var client: JellyfinClient {
        get throws { JellyfinClient(server: try ServerAddress("test.invalid"), http: http) }
    }

    private func session(_ user: String = "alice") async throws -> JellyfinSession {
        session(try await client.signIn(username: user, password: "\(user)-password"))
    }

    private func session(_ signIn: SignIn) -> JellyfinSession {
        var http = http
        http.token = signIn.token
        return JellyfinSession(account: signIn.account, http: http)
    }

    // MARK: Signing in

    @Test func readsServerInfo() async throws {
        let info = try await client.serverInfo()
        #expect(info.version.hasPrefix("12."))
        #expect(try await session().account.id.serverID == info.id)
    }

    @Test func rejectsWrongPassword() async throws {
        await #expect(throws: JellyfinError.unauthorized) {
            try await client.signIn(username: "alice", password: "wrong")
        }
    }

    @Test func rejectsPathThatIsNotJellyfin() async throws {
        let elsewhere = HTTP(baseURL: http.baseURL.appending(path: "elsewhere"), identity: http.identity)
        await #expect(throws: JellyfinError.notJellyfin) {
            try await JellyfinClient(server: ServerAddress("test.invalid"), http: elsewhere).serverInfo()
        }
    }

    @Test func secondAccountKeepsFirstSignedIn() async throws {
        let alice = try await session("alice")
        let bob = try await session("bob")
        #expect(alice.account.id != bob.account.id)
        #expect(try await alice.recentlyAddedAlbums(limit: 1).count == 1)
        #expect(try await bob.recentlyPlayedTracks(limit: 10).isEmpty)
    }

    @Test func signOutRevokesToken() async throws {
        let session = try await session()
        try await session.signOut()
        await #expect(throws: JellyfinError.unauthorized) {
            try await session.recentlyAddedAlbums(limit: 1)
        }
    }

    @Test func quickConnectSignsIn() async throws {
        #expect(try await client.isQuickConnectEnabled())
        let request = try await client.startQuickConnect()
        #expect(try await !client.isApproved(request))

        let approver = HTTP(
            baseURL: http.baseURL,
            identity: ClientIdentity(client: "Other", device: "Other", deviceID: UUID().uuidString, version: "1")
        )
        let bob = try await JellyfinClient(server: ServerAddress("test.invalid"), http: approver)
            .signIn(username: "bob", password: "bob-password")
        var authorized = approver
        authorized.token = bob.token
        try await authorized.send("POST", "QuickConnect/Authorize", query: ["code": request.code])

        let signIn = try await client.signIn(whenApproved: request)
        #expect(signIn.account.username == "bob")
        #expect(try await session(signIn).recentlyAddedAlbums(limit: 1).count == 1)
    }

    @Test func waitingForQuickConnectCanBeCancelled() async throws {
        let client = try client
        let request = try await client.startQuickConnect()
        let waiting = Task { try await client.signIn(whenApproved: request, checkingEvery: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(100))
        waiting.cancel()
        await #expect(throws: (any Error).self) { try await waiting.value }
    }

    @Test func unknownQuickConnectSecretIsExpired() async throws {
        await #expect(throws: JellyfinError.quickConnectExpired) {
            try await client.isApproved(QuickConnectRequest(code: "000000", secret: "unknown"))
        }
    }

    // MARK: Library

    @Test func ordersPlayedTracks() async throws {
        let session = try await session()
        #expect(try await session.recentlyPlayedTracks(limit: 10).map(\.title) == ["Solo", "Yankee"])
        let most = try await session.mostPlayedTracks(limit: 10)
        #expect(most.map(\.title) == ["Yankee", "Solo"])
        #expect(most.map(\.playCount) == [2, 1])
    }

    @Test func listsRecentlyAddedAlbums() async throws {
        let albums = try await session().recentlyAddedAlbums(limit: 10)
        #expect(Set(albums.map(\.title)) == ["Double", "Single"])
        #expect(albums.first { $0.title == "Double" }?.artist == "Alpha")
    }

    @Test func fetchesAlbumsInTheOrderAsked() async throws {
        let session = try await session()
        let albums = try await session.recentlyAddedAlbums(limit: 10)
        let ids = albums.map(\.id)
        let missing = ItemID(serverID: ids[0].serverID, itemID: "00000000000000000000000000000001")
        #expect(try await session.albums(ids + [missing]).map(\.id) == ids)
        #expect(try await session.albums(ids.reversed()).map(\.id) == ids.reversed())
        #expect(try await session.albums([]).isEmpty)
    }

    @MainActor @Test func homeLoadsEverySection() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        let home = HomeModel(repository: try await session(), cacheFile: cache)
        await home.refresh()
        #expect(home[.recentlyPlayed].items?.map(\.title) == ["Single", "Double"])
        #expect(home[.mostPlayed].items?.map(\.title) == ["Double", "Single"])
        #expect(home[.recentlyAdded].items?.count == 2)
        #expect(home[.playlists].items?.map(\.title) == ["Mix"])
        #expect(home[.favorites].items?.map(\.title) == ["Double", "Solo"])
    }

    @Test func listsFavorites() async throws {
        let session = try await session()
        #expect(try await session.favoriteAlbums(offset: 0, limit: 10).items.map(\.title) == ["Double"])
        #expect(try await session.favoriteTracks(offset: 0, limit: 10).items.map(\.title) == ["Solo"])
    }

    @Test func ordersAlbumByDiscThenTrack() async throws {
        let session = try await session()
        let album = try #require(try await session.favoriteAlbums(offset: 0, limit: 1).items.first)
        let tracks = try await session.tracks(inAlbum: album.id)
        #expect(tracks.map(\.title) == ["Zulu", "Mike", "Yankee", "Bravo"])
        #expect(tracks.map(\.discNumber) == [1, 1, 2, 2])
        #expect(tracks.map(\.trackNumber) == [1, 2, 1, 2])
        #expect(tracks.allSatisfy { $0.albumID == album.id && $0.duration == .seconds(2) })
    }

    @Test func pagesPlaylistInOrderWithRepeats() async throws {
        let session = try await session()
        let playlists = try await session.playlists(offset: 0, limit: 10).items
        #expect(playlists.map(\.title) == ["Mix"]) // not the video playlist
        let mix = try #require(playlists.first)
        #expect(mix.trackCount == 3)

        let first = try await session.tracks(inPlaylist: mix.id, offset: 0, limit: 2)
        #expect(first.items.map(\.title) == ["Yankee", "Solo"])
        let next = try #require(first.nextOffset)
        let last = try await session.tracks(inPlaylist: mix.id, offset: next, limit: 2)
        #expect(last.items.map(\.title) == ["Yankee"])
        #expect(last.nextOffset == nil)
    }

    @Test func loadsArtworkThroughTrack() async throws {
        let session = try await session()
        let track = try #require(try await session.mostPlayedTracks(limit: 1).first)
        let artwork = try #require(track.artwork)
        let (data, response) = try await URLSession.shared.data(from: session.artworkURL(for: artwork, pixels: 100))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(response.mimeType?.hasPrefix("image/") == true)
        #expect(!data.isEmpty)
    }
}
