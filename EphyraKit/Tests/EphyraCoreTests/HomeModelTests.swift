@testable import EphyraCore
import Foundation
import Synchronization
import Testing

private func id(_ name: String) -> ItemID { ItemID(serverID: "s", itemID: name) }

private func track(_ name: String, album: String?, plays: Int = 1) -> Track {
    Track(id: id(name), title: name, albumID: album.map(id), isFavorite: false, playCount: plays)
}

private struct Offline: Error {}

/// Answers from memory, with failures that a test can switch on.
final class FakeRepository: MusicRepository {
    let failing = Mutex<Set<HomeSection>>([])
    let failure: any Error & Sendable
    let lyricLines: [LyricLine]
    /// Nil fails.
    let foundItems: [SearchItem]?
    let lyricsError: (any Error)?

    init(
        failing: Set<HomeSection> = [], failure: any Error & Sendable = Offline(), lyrics: [LyricLine] = [],
        lyricsError: (any Error)? = nil, items: [SearchItem]? = []
    ) {
        self.failure = failure
        lyricLines = lyrics
        foundItems = items
        self.lyricsError = lyricsError
        self.failing.withLock { $0 = failing }
    }

    private func check(_ section: HomeSection) throws {
        if failing.withLock({ $0.contains(section) }) { throw failure }
    }

    let libraries = Mutex<[MusicLibrary]?>([])
    let shown = Mutex<[ItemID]?>(nil)
    func musicLibraries() async throws -> [MusicLibrary] {
        guard let libraries = libraries.withLock({ $0 }) else { throw failure }
        return libraries
    }
    func showOnly(_ libraries: [ItemID]?) { shown.withLock { $0 = libraries } }
    func recentlyPlayedTracks(limit: Int) async throws -> [Track] {
        try check(.recentlyPlayed)
        return [track("1", album: "B"), track("2", album: "A"), track("3", album: "B")]
    }
    func mostPlayedTracks(limit: Int) async throws -> [Track] {
        try check(.mostPlayed)
        return []
    }
    func recentlyAddedAlbums(limit: Int) async throws -> [Album] {
        try check(.recentlyAdded)
        return try await albums([id("New")])
    }
    func albums(_ ids: [ItemID]) async throws -> [Album] {
        ids.map { Album(id: $0, title: $0.itemID, isFavorite: false) }
    }
    func items(_ ids: [ItemID]) async throws -> [SearchItem] {
        guard let foundItems else { throw failure }
        return foundItems
    }
    func artists(offset: Int, limit: Int) async throws -> Page<Artist> { Page(items: [], nextOffset: nil) }
    func albums(sortedBy order: AlbumOrder, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: [], nextOffset: nil)
    }
    func tracks(sortedBy order: SongOrder, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: [], nextOffset: nil)
    }
    func artists(matching text: String, offset: Int, limit: Int) async throws -> Page<Artist> {
        Page(items: [], nextOffset: nil)
    }
    func albums(matching text: String, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: [], nextOffset: nil)
    }
    func tracks(matching text: String, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: [], nextOffset: nil)
    }
    func randomTracks(limit: Int) async throws -> [Track] { [] }
    func tracks(inAlbums ids: [ItemID]) async throws -> [Track] { [] }
    func artist(_ id: ItemID) async throws -> Artist { throw JellyfinError.unexpectedResponse }
    func tracks(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        Page(items: [], nextOffset: nil)
    }
    func similarArtists(to id: ItemID, limit: Int) async throws -> [Artist] { [] }
    func albums(byArtist id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: [], nextOffset: nil)
    }
    func search(_ text: String, limit: Int) async throws -> SearchResults {
        SearchResults(artists: [], albums: [], tracks: [], playlists: [])
    }
    func otherAlbums(byArtistOf album: Album, limit: Int) async throws -> [Album] { [] }
    func createPlaylist(named name: String) async throws {}
    func options(ofPlaylist id: ItemID) async throws -> PlaylistOptions? { nil }
    func updatePlaylist(_ id: ItemID, name: String, isPublic: Bool) async throws {}
    func setArtwork(_ jpeg: Data, ofPlaylist id: ItemID) async throws {}
    func playlists(sortedBy order: PlaylistOrder, offset: Int, limit: Int) async throws -> Page<Playlist> {
        try check(.playlists)
        return Page(items: [Playlist(id: id("P"), title: "P")], nextOffset: nil)
    }
    func genres(offset: Int, limit: Int) async throws -> Page<Genre> { Page(items: [], nextOffset: nil) }
    func albums(inGenre id: ItemID, offset: Int, limit: Int) async throws -> Page<Album> {
        Page(items: [], nextOffset: nil)
    }
    func add(_ item: ItemID, toPlaylist id: ItemID) async throws {}
    func details(ofTrack id: ItemID) async throws -> TrackDetails {
        TrackDetails(bitrate: nil, hasLyrics: false, isFavorite: false)
    }
    func lyrics(for track: ItemID) async throws -> [LyricLine] {
        if let lyricsError { throw lyricsError }
        return lyricLines
    }
    func setFavorite(_ isFavorite: Bool, for id: ItemID) async throws {}
    /// The songs of albums and playlists. Asking for others fails.
    let lists = Mutex<[String: [Track]]>([:])
    let isSlow = Mutex(false)
    func tracks(inAlbum id: ItemID) async throws -> [Track] {
        if isSlow.withLock({ $0 }) { try await Task.sleep(for: .seconds(60)) }
        guard let tracks = lists.withLock({ $0[id.itemID] }) else { throw failure }
        return tracks
    }
    func tracks(inPlaylist id: ItemID, offset: Int, limit: Int) async throws -> Page<Track> {
        let tracks = try await tracks(inAlbum: id), end = min(offset + limit, tracks.count)
        return Page(items: Array(tracks[min(offset, end)..<end]), nextOffset: end < tracks.count ? end : nil)
    }
    func artworkURL(for artwork: Artwork, pixels: Int) -> URL { URL(string: "https://example.com")! }
}

@MainActor
final class HomeModelTests {
    private let cache = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/home.json")

    deinit {
        try? FileManager.default.removeItem(at: cache.deletingLastPathComponent())
    }

    @Test func recencyKeepsFirstAppearance() {
        let tracks = [track("1", album: "B"), track("2", album: nil), track("3", album: "A"), track("4", album: "B")]
        #expect(HomeModel.albumsByRecency(tracks, limit: 10) == [id("B"), id("A")])
        #expect(HomeModel.albumsByRecency(tracks, limit: 1) == [id("B")])
    }

    @Test func playCountsAddUpAcrossAnAlbum() {
        let tracks = [
            track("1", album: "Single", plays: 5),
            track("2", album: "Album", plays: 3), track("3", album: "Album", plays: 3),
            track("4", album: "Tie", plays: 5),
        ]
        #expect(HomeModel.albumsByPlayCount(tracks, limit: 10) == [id("Album"), id("Single"), id("Tie")])
    }

    @Test func oneFailureLeavesTheOtherSectionsAlone() async {
        let repository = FakeRepository(failing: [.playlists])
        let home = HomeModel(repository: repository, cacheFile: cache)
        #expect(home[.playlists].items == nil)
        await home.refresh()
        #expect(home[.recentlyPlayed].items?.map(\.title) == ["B", "A"])
        #expect(home[.mostPlayed].items == [])
        #expect(home[.playlists].items == nil)
        #expect(home[.playlists].failure is Offline)

        repository.failing.withLock { $0 = [] }
        await home.retry(.playlists)
        #expect(home[.playlists].items?.map(\.title) == ["P"])
        #expect(home[.playlists].failure == nil)
    }

    @Test func relaunchShowsCachedItemsEvenWhenOffline() async {
        await HomeModel(repository: FakeRepository(), cacheFile: cache).refresh()

        let offline = FakeRepository(failing: Set(HomeSection.allCases))
        let relaunched = HomeModel(repository: offline, cacheFile: cache)
        #expect(relaunched[.recentlyPlayed].items?.map(\.title) == ["B", "A"])
        await relaunched.refresh()
        #expect(relaunched[.recentlyPlayed].items?.map(\.title) == ["B", "A"])
        #expect(relaunched[.recentlyPlayed].failure is Offline)
    }

    @Test func rejectedTokenIsReported() async {
        let repository = FakeRepository(failing: [.recentlyAdded], failure: JellyfinError.unauthorized)
        let home = HomeModel(repository: repository, cacheFile: cache)
        await home.refresh()
        #expect(home.isUnauthorized)
    }

    @Test func pagerLoadsEverythingOnceWhenAskedTwice() async {
        let calls = Mutex(0)
        let pager = Pager<Int> { offset in
            calls.withLock { $0 += 1 }
            return Page(items: [offset], nextOffset: offset < 3 ? offset + 1 : nil)
        }
        async let first: Void = pager.loadAll()
        async let second: Void = pager.loadAll()
        _ = await (first, second)
        #expect(pager.items == [0, 1, 2, 3])
        #expect(calls.withLock { $0 } == 4)
    }

    @Test func pagerLoadsEveryPageAndRetries() async {
        let failOnce = Mutex(true)
        let pager = Pager<Int> { offset in
            if offset == 2, failOnce.withLock({ let fail = $0; $0 = false; return fail }) { throw Offline() }
            return Page(items: [offset, offset + 1], nextOffset: offset < 4 ? offset + 2 : nil)
        }
        await pager.loadMore()
        await pager.loadMore()
        #expect(pager.items == [0, 1])
        #expect(pager.failure is Offline)
        for _ in 0..<5 { await pager.loadMore() }
        #expect(pager.items == [0, 1, 2, 3, 4, 5])
        #expect(pager.failure == nil)
        #expect(pager.nextOffset == nil)
    }
}
