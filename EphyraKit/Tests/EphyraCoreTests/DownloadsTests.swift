@testable import EphyraCore
import Foundation
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension FakeRepository: PlaybackSource {
    func streamURL(for track: ItemID, quality: StreamingQuality) -> URL {
        URL(string: "https://example.com/\(track.itemID)?quality=\(quality.rawValue)")!
    }
    func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest {
        URLRequest(url: streamURL(for: track, quality: quality))
    }
    func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] { [] }
    func report(_ report: PlaybackReport) async throws {}
}

/// Writes files when a test says so. Outlives a `Downloads`, as the system does.
@MainActor
private final class FakeDownloader: FileDownloader {
    let root: URL
    private(set) var requests: [String: URLRequest] = [:]
    private var handlers: [String: (DownloadEvent, String) -> Void] = [:]

    init(root: URL) { self.root = root }

    var loading: [String] { requests.keys.sorted() }

    func listen(in folder: String, handler: ((DownloadEvent, String) -> Void)?) { handlers[folder] = handler }
    func running(in folder: String) async -> Set<String> { Set(requests.keys) }
    func start(_ request: URLRequest, id: String, in folder: String) {
        #expect(requests[id] == nil)
        requests[id] = request
    }
    func cancel(_ ids: Set<String>, in folder: String) {
        for id in ids { requests[id] = nil }
    }

    func finish(_ ids: String..., in folder: String = "Account") throws {
        for id in ids {
            requests[id] = nil
            try Data(count: 1000).write(to: root.appending(path: "\(folder)/Downloads/\(id).flac"))
            handlers[folder]?(.finished(file: "\(id).flac"), id)
        }
    }

    func send(_ event: DownloadEvent, for id: String) {
        if case .failed = event { requests[id] = nil }
        handlers["Account"]?(event, id)
    }
}

@MainActor
final class DownloadsTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
    private let server = FakeRepository()
    private let settings = AppSettings()
    private let downloader: FakeDownloader

    init() { downloader = FakeDownloader(root: root) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func id(_ name: String) -> ItemID { ItemID(serverID: "s", itemID: name) }

    private func track(_ name: String, artwork: String? = nil) -> Track {
        Track(
            id: id(name), title: name, albumID: id("album"), duration: .seconds(1), isFavorite: false, playCount: 0,
            artwork: artwork.map { Artwork(itemID: id($0), tag: "t") }
        )
    }

    private func album(_ name: String) -> SearchItem { .album(Album(id: id(name), title: name, isFavorite: false)) }
    private func playlist(_ name: String) -> SearchItem { .playlist(Playlist(id: id(name), title: name)) }

    private func list(_ names: String..., of id: String) {
        server.lists.withLock { $0[id] = names.map { track($0) } }
    }

    private func started() async -> Downloads {
        let downloads = Downloads(
            source: server, folder: root.appending(path: "Account"), downloader: downloader, settings: settings,
            fetchImage: { _ in Data("image".utf8) }
        )
        await downloads.start()
        return downloads
    }

    private func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Account/Downloads").path)) ?? [])
            .filter { $0.hasSuffix(".flac") }.sorted()
    }

    @Test func downloadsAnAlbum() async throws {
        list("a", "b", of: "A")
        let downloads = await started()
        #expect(downloads.state(of: id("A")) == .none)
        downloads.download(album("A"))
        #expect(downloads.state(of: id("A")) == .loading(0))
        await downloads.finishLoading()
        #expect(downloader.loading == ["a", "b"])

        try downloader.finish("a")
        downloader.send(.progress(0.5), for: "b")
        #expect(downloads.state(of: id("A")) == .loading(0.75))
        #expect(downloads.isDownloaded(id("a")) && !downloads.isDownloaded(id("b")))
        try downloader.finish("b")
        #expect(downloads.state(of: id("A")) == .done)
        #expect(downloads.state(of: id("b")) == .done && !downloads.isChosen(id("b")))
        #expect(downloads.audioBytes == 2000)
        #expect(downloads.audio(for: id("a"))?.url.lastPathComponent == "a.flac")
        #expect(downloads.audio(for: id("a"))?.bitrate == 8000)
        #expect(downloads.allTracks.map(\.title) == ["a", "b"])
    }

    @Test func filesThatArriveWithoutTheAppAreFound() async throws {
        list("a", "b", "c", of: "A")
        let first = await started()
        first.download(album("A"))
        await first.finishLoading()
        first.stop()

        try downloader.finish("a")
        downloader.cancel(["b"], in: "Account") // The system gave up on it.
        let second = await started()
        #expect(second.isDownloaded(id("a")))
        #expect(second.items.map(\.id) == [id("A")])
        #expect(downloader.loading == ["b", "c"]) // Only b was asked for again, or the fake complains.
        #expect(second.state(of: id("A")) == .loading(1.0 / 3))
    }

    @Test func sharedSongsStayUntilNothingNeedsThem() async throws {
        list("a", "b", of: "A")
        list("b", "c", "b", of: "P")
        let downloads = await started()
        downloads.download(album("A"))
        downloads.download(playlist("P"))
        await downloads.finishLoading()
        #expect(downloader.loading == ["a", "b", "c"])
        try downloader.finish("a", "b")
        downloads.remove(id("A"))
        #expect(files() == ["b.flac"])
        #expect(downloader.loading == ["c"])
        downloads.remove(id("P"))
        #expect(files().isEmpty && downloader.loading.isEmpty)

        // A file that was already on its way when its song was removed.
        try downloader.finish("c")
        #expect(files().isEmpty)
    }

    @Test func failuresCanBeRetried() async throws {
        let downloads = await started()
        downloads.download(.track(track("a")))
        downloader.send(.failed(JellyfinError.http(status: 500)), for: "a")
        #expect(downloads.state(of: id("a")) == .failed)
        #expect(downloads.failure(of: id("a")) as? JellyfinError == .http(status: 500))
        downloads.download(.track(track("a")))
        #expect(downloads.state(of: id("a")) == .loading(0))
        #expect(downloads.items.count == 1)
        try downloader.finish("a")
        #expect(downloads.state(of: id("a")) == .done && downloads.failure(of: id("a")) == nil)

        // The server cannot even list the songs.
        downloads.download(album("Unknown"))
        await downloads.finishLoading()
        #expect(downloads.state(of: id("Unknown")) == .failed)
    }

    @Test func settingsReachTheRequests() async {
        settings.downloadQuality = .kbps192
        let downloads = await started()
        downloads.download(.track(track("a")))
        #expect(downloader.requests["a"]?.url?.query() == "quality=192")
        #expect(downloader.requests["a"]?.allowsCellularAccess == false)
        settings.downloadsOverCellular = true
        settings.downloadQuality = .original
        downloads.applySettings()
        #expect(downloader.requests["a"]?.url?.query() == "quality=0")
        #expect(downloader.requests["a"]?.allowsCellularAccess == true)
    }

    @Test func playlistsFollowTheServer() async throws {
        list("a", "b", of: "P")
        let first = await started()
        first.download(playlist("P"))
        await first.finishLoading()
        try downloader.finish("a", "b")
        first.stop()

        list("b", "c", of: "P")
        settings.updatesDownloadedPlaylists = false
        let still = await started()
        #expect(files() == ["a.flac", "b.flac"] && downloader.loading.isEmpty)
        still.stop()

        settings.updatesDownloadedPlaylists = true
        let second = await started()
        #expect(files() == ["b.flac"] && downloader.loading == ["c"])
        second.stop()

        // Rather a problem of the server than a reason to delete everything.
        list(of: "P")
        _ = await started()
        #expect(files() == ["b.flac"])
        server.lists.withLock { $0["P"] = nil }
        _ = await started()
        #expect(files() == ["b.flac"])
    }

    @Test func artworkAndDetailsComeAlong() async throws {
        let downloads = await started()
        let song = track("a", artwork: "cover")
        downloads.download(.track(song))
        try downloader.finish("a")
        await downloads.finishLoading()
        #expect(downloads.details(of: id("a")) != nil)
        let artwork = try #require(song.artwork)
        let file = try #require(downloads.artworkFile(for: artwork))
        #expect(try Data(contentsOf: file) == Data("image".utf8))
        downloads.removeAll()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(files().isEmpty && downloads.items.isEmpty)
    }

    @Test func namesCannotLeaveTheFolder() async {
        let downloads = await started()
        downloads.download(.track(track("../../a")))
        #expect(downloader.loading.isEmpty)
    }

    @Test func nothingComesBackAfterSigningOut() async throws {
        let downloads = await started()
        downloads.download(.track(track("a")))
        try FileManager.default.removeItem(at: root)
        downloads.stop()
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test func downloadsStandInForTheServer() async throws {
        list("a", "b", of: "A")
        let downloads = await started()
        let repository = OfflineRepository(server: server, downloads: downloads, patience: .milliseconds(50))
        downloads.download(album("A"))
        downloads.download(.track(track("single")))
        await downloads.finishLoading()
        try downloader.finish("single")

        list("new", of: "A")
        #expect(try await repository.tracks(inAlbum: id("A")).map(\.title) == ["new"]) // The server knows best.
        server.isSlow.withLock { $0 = true }
        #expect(try await repository.tracks(inAlbum: id("A")).map(\.title) == ["a", "b"])
        #expect(try await repository.tracks(inPlaylist: id("A"), offset: 1, limit: 1).items.map(\.title) == ["b"])
        server.isSlow.withLock { $0 = false }
        server.lists.withLock { $0 = [:] }
        #expect(try await repository.tracks(inAlbum: id("A")).map(\.title) == ["a", "b"])
        // Single songs make up what there is of their album.
        #expect(try await repository.tracks(inAlbum: id("album")).map(\.title) == ["single"])
        await #expect(throws: (any Error).self) { try await repository.tracks(inAlbum: id("other")) }
    }
}
