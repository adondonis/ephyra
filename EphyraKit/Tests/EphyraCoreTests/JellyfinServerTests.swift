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

    @Test func loadsProfilePicture() async throws {
        let alice = try await session("alice")
        let tag = try #require(try await alice.imageTag())
        #expect(alice.account.imageTag == tag)
        // Without signing in, because images are loaded without the token.
        let (_, response) = try await URLSession.shared.data(from: alice.profileImageURL(tag: tag))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(response.mimeType == "image/png")

        #expect(try await session("bob").imageTag() == nil)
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
        #expect(Set(albums.map(\.title)) == ["Double", "Single", "Older", "Newer", "Converted"])
        #expect(albums.first { $0.title == "Double" }?.artist == "Alpha")
        #expect(albums.first { $0.title == "Double" }?.genres == ["Jazz"])
        #expect(albums.first { $0.title == "Double" }?.overview == "First paragraph.\n\nSecond paragraph.")
        #expect(albums.first { $0.title == "Single" }?.overview == nil)
    }

    /// The server's own list of latest items leaves these out if a library without music comes first.
    @Test func recentlyAddedIncludesPlayedAlbums() async throws {
        let session = try await session("dave")
        let before = try await session.recentlyAddedAlbums(limit: 10)
        let newest = try #require(before.first)
        try await session.http.send(
            "POST", "UserPlayedItems/\(newest.id.itemID)", query: ["userId": session.account.id.userID]
        )
        #expect(try await session.recentlyAddedAlbums(limit: 10).map(\.title) == before.map(\.title))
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

    @Test func findsOtherAlbumsByTheArtist() async throws {
        let session = try await session()
        let albums = try await session.recentlyAddedAlbums(limit: 10)
        let single = try #require(albums.first { $0.title == "Single" })
        #expect(try await session.otherAlbums(byArtistOf: single, limit: 10).map(\.title) == ["Newer", "Older"])
        var compilation = single
        compilation.artist = "Various Artists"
        #expect(try await session.otherAlbums(byArtistOf: compilation, limit: 10).isEmpty)
        let double = try #require(albums.first { $0.title == "Double" })
        #expect(double.artistID != nil)
        #expect(try await session.otherAlbums(byArtistOf: double, limit: 10).isEmpty)
    }

    @MainActor @Test func homeLoadsEverySection() async throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        let home = HomeModel(repository: try await session(), cacheFile: cache)
        await home.refresh()
        #expect(home[.recentlyPlayed].items?.map(\.title) == ["Single", "Double"])
        #expect(home[.mostPlayed].items?.map(\.title) == ["Double", "Single"])
        #expect(home[.recentlyAdded].items?.count == 5)
        #expect(home[.playlists].items?.map(\.title) == ["Favorite Songs", "Mix"])
    }

    @Test func listsTheWholeLibraryByName() async throws {
        let session = try await session()
        let artists = try await session.artists(offset: 0, limit: 10)
        #expect(artists.items.map(\.name) == ["Alpha", "Beta", "Gamma"])
        #expect(artists.nextOffset == nil)
        #expect(try await session.albums(byArtist: artists.items[1].id, offset: 0, limit: 10).items.prefix(2)
            .map(\.title) == ["Newer", "Older"])

        let albums = try await session.albums(offset: 0, limit: 3)
        #expect(albums.items.map(\.title) == ["Converted", "Double", "Newer"])
        #expect(try await session.albums(offset: try #require(albums.nextOffset), limit: 3).items.map(\.title)
            == ["Older", "Single"])

        let tracks = try await session.tracks(offset: 0, limit: 100)
        #expect(tracks.items.map(\.title) == ["Bravo", "Mike", "Oscar", "Papa", "Quebec", "Solo", "Yankee", "Zulu"])
        #expect(try await session.artists(offset: 2, limit: 10).items.map(\.name) == ["Gamma"])
    }

    @Test func loadsAnArtistsPage() async throws {
        let session = try await session()
        let artists = try await session.artists(offset: 0, limit: 10).items
        let beta = try #require(artists.first { $0.name == "Beta" })
        #expect(try await session.artist(beta.id).name == "Beta")
        #expect(try await session.artist(beta.id).isFavorite == false)

        let top = try await session.tracks(byArtist: beta.id, offset: 0, limit: 2)
        #expect(top.items.map(\.title) == ["Solo", "Papa"]) // Solo was played, the others go by name.
        #expect(try await session.tracks(byArtist: beta.id, offset: try #require(top.nextOffset), limit: 2)
            .items.map(\.title) == ["Quebec"])

        // Everyone but Beta. In no fixed order, because the server shuffles artists that are equally similar, and
        // without genres of their own these all are.
        let similar = try await session.similarArtists(to: beta.id, limit: 10)
        #expect(similar.map(\.name).sorted() == ["Alpha", "Gamma"])
    }

    @Test func knowsReleaseDatesBeyondTheYear() async throws {
        let session = try await session()
        let albums = try await session.recentlyAddedAlbums(limit: 10)
        let newer = try #require(albums.first { $0.title == "Newer" })
        #expect(newer.year == 2011)
        #expect(newer.releaseDate?.formatted(.iso8601.year().month().day()) == "2011-03-06")
        let older = try #require(albums.first { $0.title == "Older" })
        #expect(older.year == 2001)
        #expect(older.releaseDate == nil)
    }

    @Test func searchesEveryKind() async throws {
        let session = try await session()
        let artist = try await session.search("bet", limit: 10)
        #expect(artist.artists.map(\.name) == ["Beta"])
        let album = try await session.search("doub", limit: 10)
        #expect(album.albums.map(\.title) == ["Double"])
        let track = try await session.search("yank", limit: 10)
        #expect(track.tracks.map(\.title) == ["Yankee"])
        #expect(track.artists.isEmpty && track.albums.isEmpty)
        let playlist = try await session.search("mix", limit: 10)
        #expect(playlist.playlists.map(\.title) == ["Mix"])
        #expect(try await session.search("nothing & nobody", limit: 10).isEmpty)
    }

    @Test func listsGenresWithTheirAlbums() async throws {
        let session = try await session()
        let genres = try await session.genres(offset: 0, limit: 10)
        #expect(genres.items.map(\.name) == ["Ambient", "Jazz"])
        #expect(genres.nextOffset == nil)
        let second = try await session.genres(offset: 1, limit: 1).items
        #expect(second.map(\.name) == ["Jazz"])
        let ambient = try #require(genres.items.first)
        #expect(try await session.albums(inGenre: ambient.id, offset: 0, limit: 10).items.map(\.title) == ["Converted"])
        let jazz = try #require(second.first)
        let page = try await session.albums(inGenre: jazz.id, offset: 0, limit: 3)
        #expect(page.items.map(\.title) == ["Double", "Newer", "Older"])
        #expect(page.nextOffset == 3)
    }

    @Test func favoriteSongsAreAPlaylist() async throws {
        let session = try await session()
        let favorites = try #require(try await session.playlists(offset: 0, limit: 10).items.first)
        #expect(favorites.isFavorites)
        #expect(favorites.trackCount == 1) // The favorite album does not count.
        #expect(try await session.tracks(inPlaylist: favorites.id, offset: 0, limit: 10).items.map(\.title) == ["Solo"])
        #expect(try await session.search("favorite", limit: 10).playlists == [favorites])
        #expect(try await session.playlists(offset: 1, limit: 10).items.isEmpty)
    }

    @Test func findsPinnedItems() async throws {
        let session = try await session()
        let playlists = try await session.playlists(offset: 0, limit: 10).items
        let album = try #require(try await session.search("Double", limit: 1).albums.first)
        let missing = ItemID(serverID: album.id.serverID, itemID: "00000000000000000000000000000001")
        let song = try #require(try await session.search("Yankee", limit: 1).tracks.first)
        let items = try await session.items(playlists.map(\.id) + [album.id, song.id, missing])
        #expect(Set(items) == Set(playlists.map(SearchItem.playlist) + [.album(album), .track(song)]))
        #expect(try await session.items([]).isEmpty)
        // A pin for the favorite songs stays while there are none.
        let carol = try await self.session("carol")
        let favorites = try #require(playlists.first { $0.isFavorites })
        #expect(try await carol.items([favorites.id]).map(\.title) == ["Favorite Songs"])
    }

    @Test func ordersAlbumByDiscThenTrack() async throws {
        let session = try await session()
        let album = try #require(try await session.search("Double", limit: 1).albums.first)
        let tracks = try await session.tracks(inAlbum: album.id)
        #expect(tracks.map(\.title) == ["Zulu", "Mike", "Yankee", "Bravo"])
        #expect(tracks.map(\.discNumber) == [1, 1, 2, 2])
        #expect(tracks.map(\.trackNumber) == [1, 2, 1, 2])
        #expect(tracks.allSatisfy { $0.albumID == album.id && $0.duration == .seconds(2) })
    }

    @Test func knowsWhichAlbumsAreLossless() async throws {
        let session = try await session()
        let albums = try await session.recentlyAddedAlbums(limit: 10)
        for (title, isLossless) in [("Double", true), ("Single", false)] {
            let album = try #require(albums.first { $0.title == title })
            #expect(try await session.tracks(inAlbum: album.id).allSatisfy { $0.isLossless == isLossless })
        }
    }

    @Test func missingAlbumIsAnError() async throws {
        let session = try await session()
        let missing = ItemID(serverID: session.account.id.serverID, itemID: "00000000000000000000000000000001")
        await #expect(throws: JellyfinError.http(status: 400)) { try await session.tracks(inAlbum: missing) }
    }

    @Test func pagesPlaylistInOrderWithRepeats() async throws {
        let session = try await session()
        let playlists = try await session.playlists(offset: 0, limit: 10).items
        #expect(playlists.map(\.title) == ["Favorite Songs", "Mix"]) // not the video playlist
        let mix = try #require(playlists.last)
        #expect(mix.trackCount == 3)

        let first = try await session.tracks(inPlaylist: mix.id, offset: 0, limit: 2)
        #expect(first.items.map(\.title) == ["Yankee", "Solo"])
        let next = try #require(first.nextOffset)
        let last = try await session.tracks(inPlaylist: mix.id, offset: next, limit: 2)
        #expect(last.items.map(\.title) == ["Yankee"])
        #expect(last.nextOffset == nil)
    }

    /// The playlist is private, so other tests do not see it.
    @Test func addsToAPlaylist() async throws {
        struct Body: Encodable { let name, userId, mediaType: String; let isPublic = false }
        struct Created: Decodable { let id: String }
        let session = try await session("dave")
        let created: Created = try await session.http.post(
            "Playlists", body: Body(name: "Mine", userId: session.account.id.userID, mediaType: "Audio")
        )
        let playlist = ItemID(serverID: session.account.id.serverID, itemID: created.id)
        for title in ["Yankee", "Solo"] {
            try await session.add(try await track(title, in: session).id, toPlaylist: playlist)
        }
        #expect(try await session.tracks(inPlaylist: playlist, offset: 0, limit: 10).items.map(\.title)
            == ["Yankee", "Solo"])

        let whole: Created = try await session.http.post(
            "Playlists", body: Body(name: "Album", userId: session.account.id.userID, mediaType: "Audio")
        )
        let albumPlaylist = ItemID(serverID: playlist.serverID, itemID: whole.id)
        let double = try #require(try await session.search("Double", limit: 1).albums.first)
        try await session.add(double.id, toPlaylist: albumPlaylist)
        #expect(try await session.tracks(inPlaylist: albumPlaylist, offset: 0, limit: 10).items.map(\.title)
            == ["Zulu", "Mike", "Yankee", "Bravo"])
    }

    // MARK: Playback

    private func track(_ title: String, in session: JellyfinSession) async throws -> Track {
        for album in try await session.recentlyAddedAlbums(limit: 10) {
            if let track = try await session.tracks(inAlbum: album.id).first(where: { $0.title == title }) {
                return track
            }
        }
        throw JellyfinError.unexpectedResponse
    }

    @Test func loadsQualityAndLyrics() async throws {
        let session = try await session()
        let solo = try await track("Solo", in: session).id
        let details = try await session.details(ofTrack: solo)
        let beta = try #require(try await session.artists(offset: 1, limit: 1).items.first)
        #expect(details == TrackDetails(
            bitrate: 64_000, hasLyrics: true, isFavorite: true, artist: Artist(id: beta.id, name: "Beta")
        ))
        #expect(try await session.lyrics(for: solo)
            == [LyricLine(text: "First line", start: 0.5), LyricLine(text: "Second line", start: 1)])

        let papa = try await track("Papa", in: session).id
        let timed = try await session.lyrics(for: papa)
        #expect(timed.map(\.text) == ["Two words", "Then three more"])
        #expect(timed.last?.words.map(\.text) == ["Then ", "three ", "more"])
        #expect(timed.last?.words.map(\.start) == [1.2, 1.4, 1.6])

        let zulu = try await track("Zulu", in: session).id
        let flac = try await session.details(ofTrack: zulu)
        #expect(!flac.hasLyrics)
        #expect(try #require(flac.bitrate) > 0)
        #expect(try await session.lyrics(for: zulu).isEmpty)
    }

    @Test func findsSimilarTracks() async throws {
        let session = try await session()
        let solo = try await track("Solo", in: session).id
        // Almost everything in the library has the same genre.
        #expect(try await session.similarTracks(to: solo, limit: 25).count > 1)
    }

    @Test func changesFavorites() async throws {
        let session = try await session("bob")
        let oscar = try await track("Oscar", in: session).id
        try await session.setFavorite(true, for: oscar)
        let favorites = try #require(try await session.playlists(offset: 0, limit: 10).items.first { $0.isFavorites })
        #expect(try await session.tracks(inPlaylist: favorites.id, offset: 0, limit: 10).items.map(\.id) == [oscar])
        try await session.setFavorite(false, for: oscar)
        #expect(try await !session.playlists(offset: 0, limit: 10).items.contains { $0.isFavorites })
    }

    /// One test, because the server can fail when its very first streams start at the same moment.
    @Test func streamsPlayableFilesAndConvertsOthers() async throws {
        let session = try await session()
        var request = URLRequest(url: session.streamURL(for: try await track("Zulu", in: session).id))
        request.setValue("bytes=0-3", forHTTPHeaderField: "Range")
        let (flac, flacResponse) = try await URLSession.shared.data(for: request)
        #expect((flacResponse as? HTTPURLResponse)?.statusCode == 206) // so seeking works
        #expect(String(decoding: flac, as: UTF8.self) == "fLaC")

        let opus = session.streamURL(for: try await track("Oscar", in: session).id)
        let (playlist, playlistResponse) = try await URLSession.shared.data(from: opus)
        #expect(playlistResponse.mimeType == "application/vnd.apple.mpegurl")
        #expect(String(decoding: playlist, as: UTF8.self).contains("mp4a.40.2"))
    }

    /// What the server's dashboard shows for this account.
    private func nowPlaying(_ session: JellyfinSession) async throws -> [String] {
        struct Session: Decodable {
            struct Item: Decodable { let name: String }
            let userId: String?
            let nowPlayingItem: Item?
        }
        let sessions: [Session] = try await session.http.get("Sessions")
        return sessions.filter { $0.userId == session.account.id.userID }.compactMap(\.nowPlayingItem?.name)
    }

    /// Uses an account of its own, because it changes the play history.
    @MainActor @Test func playingUpdatesHistoryAndCounts() async throws {
        let session = try await session("carol")
        let tracks = [try await track("Mike", in: session), try await track("Solo", in: session)]
        let engine = FakeEngine()
        let player = Player(engine: engine, source: session)
        func listen() {
            for time in [0.5, 1, 1.5] { engine.onEvent?(.time(time)) }
        }
        player.play(tracks)
        listen()
        engine.onEvent?(.finished)
        listen()
        player.previous()
        player.next() // Too quick to count.
        player.previous()
        listen()
        await player.finishReporting()
        #expect(try await nowPlaying(session) == ["Mike"])
        player.stop()
        await player.finishReporting()

        #expect(try await nowPlaying(session) == [])

        let played = try await session.mostPlayedTracks(limit: 10)
        #expect(played.map(\.title) == ["Mike", "Solo"])
        #expect(played.map(\.playCount) == [2, 1])
        #expect(try await session.recentlyPlayedTracks(limit: 10).map(\.title) == ["Mike", "Solo"])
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
