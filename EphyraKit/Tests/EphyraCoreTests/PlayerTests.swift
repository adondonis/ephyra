@testable import EphyraCore
import Foundation
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
final class FakeEngine: AudioEngine {
    var isPlaying = false
    var exactPosition: TimeInterval?
    var onEvent: ((AudioEngineEvent) -> Void)?
    var loaded: [String] = []
    var startPosition: TimeInterval = 0
    var playError: (any Error)?
    var volume: Float = 1

    func load(_ url: URL, at position: TimeInterval, allowsCellular: Bool) {
        loaded.append(url.lastPathComponent)
        startPosition = position
    }
    func play() throws {
        if let playError { throw playError }
        isPlaying = true
    }
    func pause() { isPlaying = false }
    func seek(to position: TimeInterval) {}
    func stop() { isPlaying = false }
}

private final class FakeSource: PlaybackSource {
    let log = Mutex<[String]>([])
    let hasSimilar = Mutex(true)
    let qualities = Mutex<[StreamingQuality]>([])
    func streamURL(for track: ItemID, quality: StreamingQuality) -> URL {
        qualities.withLock { $0.append(quality) }
        return URL(string: "https://example.com/\(track.itemID)")!
    }
    func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest {
        URLRequest(url: streamURL(for: track, quality: quality))
    }
    func similarTracks(to track: ItemID, limit: Int) async throws -> [Track] {
        (hasSimilar.withLock { $0 } ? [track.itemID, "x", "y"] : [track.itemID]).flatMap { tracks($0) }
    }
    func report(_ report: PlaybackReport) async throws {
        log.withLock { $0.append("\(report.event) \(report.track.itemID) \(Int(report.position))"
            + (report.event == .progress && report.isPaused ? " paused" : "")) }
    }
}

private struct Broken: Error {}

@MainActor
private final class FakeDevice {
    var isCellular = false
    var isOffline = false
    var files: Set<String> = []

    var conditions: PlaybackConditions {
        var conditions = PlaybackConditions()
        conditions.isCellular = { self.isCellular }
        conditions.isOffline = { self.isOffline }
        conditions.localAudio = { id in
            self.files.contains(id.itemID)
                ? LocalAudio(url: URL(filePath: "/file-\(id.itemID)"), bitrate: 96_000) : nil
        }
        return conditions
    }
}

private func tracks(_ names: String...) -> [Track] {
    names.map {
        Track(
            id: ItemID(serverID: "s", itemID: $0), title: $0, duration: .seconds(100), isFavorite: false, playCount: 0
        )
    }
}

struct PlayQueueTests {
    private func titles(_ queue: PlayQueue) -> [String] { queue.entries.map(\.track.title) }

    @Test func emptyOrOutOfRangeIsNil() {
        #expect(PlayQueue([]) == nil)
        #expect(PlayQueue(tracks("a"), startingAt: 1) == nil)
    }

    @Test func stopsAtBothEndsUnlessRepeating() throws {
        var queue = try #require(PlayQueue(tracks("a", "b")))
        var moves = [queue.moveToPrevious(), queue.moveToNext(), queue.moveToNext()]
        #expect(moves == [false, true, false])
        queue.repeatMode = .all
        moves = [queue.moveToNext()]
        #expect(queue.current.track.title == "a")
        moves += [queue.moveToPrevious()]
        #expect(queue.current.track.title == "b")
        #expect(moves == [true, true])
    }

    @Test func shufflingKeepsTheCurrentTrackAndCanBeUndone() throws {
        let names = ["a", "b", "c", "d", "e", "f"]
        var queue = try #require(PlayQueue(names.flatMap { tracks($0) }, startingAt: 2))
        queue.setShuffled(true)
        #expect(queue.current.track.title == "c")
        #expect(queue.upNext.count == 5)
        #expect(titles(queue).sorted() == names)
        _ = queue.moveToNext()
        let playing = queue.current
        queue.setShuffled(false)
        #expect(titles(queue) == names)
        #expect(queue.current == playing)
    }

    @Test func movingUpcomingTracksSurvivesShuffling() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c", "d")))
        queue.moveUpNext(from: 0, to: 3) // to the end
        #expect(titles(queue) == ["a", "c", "d", "b"])
        queue.moveUpNext(from: 2, to: 0)
        #expect(titles(queue) == ["a", "b", "c", "d"])
        queue.moveUpNext(from: 1, to: 0)
        queue.moveUpNext(from: 9, to: 0) // ignored
        queue.setShuffled(true)
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "c", "b", "d"])
    }

    @Test func similarTracksStayLast() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c"), startingAt: 1))
        queue.addSimilar(tracks("b", "x", "x", "y"))
        #expect(titles(queue) == ["a", "b", "c", "x", "y"])
        queue.setShuffled(true)
        #expect(titles(queue).suffix(2) == ["x", "y"])
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "b", "c", "x", "y"])
        _ = queue.moveToNext()
        _ = queue.moveToNext()
        queue.removeSimilar()
        #expect(titles(queue) == ["a", "b", "c", "x"]) // x is playing
    }

    @Test func laterPartsOfTheListKeepItsOrder() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c"), startingAt: 1))
        queue.addChosen(tracks("d", "a")) // A playlist can repeat a track.
        #expect(titles(queue) == ["a", "b", "c", "d", "a"])
        #expect(Set(queue.entries.map(\.id)).count == 5)
        #expect(queue.index == 1)
    }

    @Test func laterPartsOfTheListAreMixedInWhileShuffled() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c", "d")))
        queue.setShuffled(true)
        _ = queue.moveToNext()
        let heard = Array(titles(queue).prefix(2)), waiting = Array(titles(queue).suffix(2))
        queue.addChosen(tracks("e", "f", "g"))
        #expect(Array(titles(queue).prefix(2)) == heard)
        #expect(titles(queue).filter(waiting.contains) == waiting) // in the order that was on screen
        #expect(titles(queue).sorted() == ["a", "b", "c", "d", "e", "f", "g"])
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "b", "c", "d", "e", "f", "g"])
        #expect(queue.current.track.title == heard[1])
    }

    @Test func nextTracksComeRightAfterTheCurrentOne() throws {
        let playlist = Playlist(id: ItemID(serverID: "s", itemID: "p"), title: "Mix")
        var queue = try #require(PlayQueue(tracks("a", "b", "c"), startingAt: 1, playlist: playlist))
        queue.addNext(tracks("n", "m"))
        #expect(titles(queue) == ["a", "b", "n", "m", "c"])
        #expect(Set(queue.entries.map(\.id)).count == 5)
        #expect(queue.currentPlaylist == playlist)
        _ = queue.moveToNext()
        #expect(queue.currentPlaylist == nil) // n is not in it
        queue.move(to: 2)
        #expect(queue.currentPlaylist == playlist)
    }

    @Test func nextTracksStayAfterTheCurrentOneWhenShufflingIsUndone() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c", "d"), startingAt: 1))
        queue.setShuffled(true)
        queue.addNext(tracks("n", "m"))
        #expect(Array(titles(queue).prefix(3)) == ["b", "n", "m"])
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "b", "n", "m", "c", "d"])
    }

    private func runs(_ queue: PlayQueue) -> [String] {
        queue.upNextRuns.map { "\($0.origin): " + $0.entries.map(\.track.title).joined() }
    }

    @Test func upNextIsDividedByOrigin() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c")))
        queue.addSimilar(tracks("x", "y"))
        #expect(runs(queue) == ["source: bc", "similar: xy"])
        _ = queue.moveToNext()
        queue.addNext(tracks("n", "m"))
        #expect(runs(queue) == ["next: nm", "source: c", "similar: xy"])
        _ = queue.moveToNext()
        #expect(runs(queue) == ["next: m", "source: c", "similar: xy"])
        // Back at the start, the added tracks are in the middle of the others.
        queue.move(to: 0)
        #expect(runs(queue) == ["source: b", "next: nm", "source: c", "similar: xy"])
    }

    @Test func shufflingLeavesAddedTracksNext() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c", "d", "e")))
        queue.addNext(tracks("n", "m", "o"))
        _ = queue.moveToNext()
        _ = queue.moveToNext()
        queue.setShuffled(true)
        #expect(queue.current.track.title == "m")
        #expect(Array(titles(queue).prefix(3)) == ["n", "m", "o"]) // n was heard already.
        #expect(titles(queue).suffix(5).sorted() == ["a", "b", "c", "d", "e"])
        queue.addChosen(tracks("f", "g"))
        #expect(queue.upNext.first?.track.title == "o")
        #expect(queue.upNextRuns.map(\.origin) == [.next, .source])
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "n", "m", "o", "b", "c", "d", "e", "f", "g"])
        #expect(queue.current.track.title == "m")
    }

    @Test func queuedTracksComeAfterEarlierOnesButBeforeTheRest() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c")))
        queue.addSimilar(tracks("x"))
        queue.addToQueue(tracks("n"))
        queue.addToQueue(tracks("m"))
        queue.addNext(tracks("l"))
        #expect(runs(queue) == ["next: lnm", "source: bc", "similar: x"])
        queue.setShuffled(true)
        queue.addToQueue(tracks("o"))
        #expect(queue.upNextRuns.first?.entries.map(\.track.title) == ["l", "n", "m", "o"])
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "l", "n", "m", "o", "b", "c", "x"])
        queue.removeAdded()
        #expect(titles(queue) == ["a", "b", "c", "x"])
    }

    @Test func skippingAheadKeepsQueuedTracks() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "c", "d")))
        queue.addNext(tracks("n", "m", "o"))
        queue.skip(to: 2)
        #expect(queue.current.track.title == "c")
        #expect(runs(queue) == ["next: nmo", "source: d"])
        // Among the queued ones, it goes on from there.
        queue.skip(to: try #require(queue.upNext.dropFirst().first).id)
        #expect(queue.current.track.title == "m")
        #expect(runs(queue) == ["next: o", "source: d"])
        queue.setShuffled(true)
        queue.setShuffled(false)
        #expect(titles(queue) == ["a", "b", "c", "n", "m", "o", "d"])
    }

    @Test func queuedTracksDoNotRepeat() throws {
        var queue = try #require(PlayQueue(tracks("a", "b")))
        queue.repeatMode = .all
        _ = queue.moveToNext()
        queue.addToQueue(tracks("n"))
        var moves = [queue.moveToNext()]
        #expect(queue.current.track.title == "n")
        moves += [queue.moveToNext()]
        #expect(moves == [true, true])
        #expect(queue.current.track.title == "a")
        #expect(titles(queue) == ["a", "b"])
    }

    @Test func nextTracksComeBeforeSimilarOnes() throws {
        var queue = try #require(PlayQueue(tracks("a")))
        queue.addSimilar(tracks("x", "y"))
        _ = queue.moveToNext()
        queue.addNext(tracks("n"))
        #expect(titles(queue) == ["a", "x", "n", "y"])
        queue.removeSimilar()
        #expect(titles(queue) == ["a", "x", "n"])
    }

    @Test func onlyChosenTracksAreFromThePlaylist() throws {
        let playlist = Playlist(id: ItemID(serverID: "s", itemID: "p"), title: "Mix")
        var queue = try #require(PlayQueue(tracks("a"), from: "Mix", playlist: playlist))
        queue.addSimilar(tracks("x"))
        #expect(queue.currentPlaylist == playlist)
        _ = queue.moveToNext()
        #expect(queue.currentPlaylist == nil)
        #expect(try #require(PlayQueue(tracks("a"), from: "Album")).currentPlaylist == nil)
    }

    @Test func favoriteChangesEveryEntryOfTheTrack() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "a")))
        queue.setFavorite(true, for: queue.current.track.id)
        #expect(queue.entries.map(\.track.isFavorite) == [true, false, true])
    }

    @Test func repeatedTracksStayApart() throws {
        var queue = try #require(PlayQueue(tracks("a", "b", "a")))
        queue.move(to: 2)
        #expect(queue.index == 2)
        queue.setShuffled(true)
        queue.setShuffled(false)
        #expect(queue.index == 2)
    }
}

/// Pages of two tracks. All but the first wait until they are let through.
@MainActor
private final class SlowList {
    private(set) var requests: [Int] = []
    var isFailing = false
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private let names: [String]
    private(set) lazy var pager = Pager<Track> { try await self.page(at: $0) }

    init(_ names: String...) { self.names = names }

    private func page(at offset: Int) async throws -> Page<Track> {
        requests.append(offset)
        if offset > 0, !isOpen { await withCheckedContinuation { waiting.append($0) } }
        if isFailing { throw Broken() }
        let end = min(offset + 2, names.count)
        return Page(items: names[offset..<end].flatMap { tracks($0) }, nextOffset: end < names.count ? end : nil)
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor
struct PlayerTests {
    private let engine = FakeEngine()
    private let source = FakeSource()
    private let settings = AppSettings()
    private let device = FakeDevice()
    private let player: Player

    init() {
        player = Player(
            engine: engine, source: source, settings: settings, conditions: device.conditions,
            streamPatience: .milliseconds(50)
        )
    }

    /// Lets the engine play on, reporting the time twice a second.
    private func listen(from start: TimeInterval = 0, to end: TimeInterval) {
        for time in stride(from: start + 0.5, through: end, by: 0.5) { engine.onEvent?(.time(time)) }
    }

    private func reports() async -> [String] {
        await player.finishReporting()
        return source.log.withLock { $0 }
    }

    @Test func playsThroughTheQueueAndStops() {
        player.play(tracks("a", "b", "c"), startingAt: 1)
        #expect(player.isPlaying)
        engine.onEvent?(.finished)
        engine.onEvent?(.finished)
        #expect(engine.loaded == ["b", "c"])
        #expect(!player.isPlaying)
        #expect(player.current?.title == "c")
        #expect(player.position == 0)

        player.resume()
        #expect(engine.loaded == ["b", "c", "c"])
    }

    @Test func repeatOneOnlyAffectsTheEndOfATrack() {
        player.play(tracks("a", "b"), from: "Album")
        #expect(player.queue?.source == "Album")
        player.setRepeatMode(.one)
        engine.onEvent?(.finished)
        #expect(engine.loaded == ["a", "a"])
        player.next()
        #expect(engine.loaded == ["a", "a", "b"])
        player.play(tracks("c"))
        #expect(player.queue?.repeatMode == .one)
    }

    @Test func autoplayContinuesWithSimilarMusic() async {
        player.play(tracks("a"))
        player.setRepeatMode(.all)
        player.setAutoplay(true)
        #expect(player.queue?.repeatMode == .off)
        await player.finishFindingSimilar()
        #expect(player.queue?.upNext.map(\.track.title) == ["x", "y"])
        engine.onEvent?(.finished)
        #expect(player.current?.title == "x")
        #expect(player.isPlaying)

        player.setRepeatMode(.one)
        #expect(!player.isAutoplayOn)
        #expect(player.queue?.upNext.isEmpty == true)

        player.setAutoplay(true)
        player.play(tracks("c")) // also for the next queue
        await player.finishFindingSimilar()
        #expect(player.queue?.upNext.map(\.track.title) == ["x", "y"])
    }

    private var queued: [String] { player.queue?.entries.map(\.track.title) ?? [] }

    @Test func playsBeforeTheWholeListHasLoaded() async {
        let list = SlowList("a", "b", "c", "d", "e")
        await list.pager.loadMore()
        let playlist = Playlist(id: ItemID(serverID: "s", itemID: "p"), title: "Mix")
        player.play(list.pager, startingAt: 1, from: "Mix", playlist: playlist)
        // Without waiting for anything.
        #expect(engine.loaded == ["b"])
        #expect(player.isPlaying)
        #expect(queued == ["a", "b"])

        list.open()
        await player.finishLoadingRest()
        #expect(queued == ["a", "b", "c", "d", "e"])
        #expect(list.requests == [0, 2, 4])
        #expect(player.current?.title == "b")
        #expect(engine.loaded == ["b"]) // The song was not interrupted.
        player.next()
        #expect(player.current?.title == "c")
        #expect(player.queue?.currentPlaylist == playlist)
    }

    @Test func shufflesBeforeTheWholeListHasLoaded() async {
        let list = SlowList("a", "b", "c", "d", "e")
        await list.pager.loadMore()
        player.shuffle(list.pager)
        let first = player.current?.title
        #expect(engine.loaded == [first])
        #expect(queued.sorted() == ["a", "b"])

        list.open()
        await player.finishLoadingRest()
        #expect(queued.first == first)
        #expect(queued.sorted() == ["a", "b", "c", "d", "e"])
        player.setShuffled(false)
        #expect(queued == ["a", "b", "c", "d", "e"])
        #expect(player.current?.title == first)
    }

    @Test func loadingForAnOldQueueDoesNotReachTheNewOne() async {
        let list = SlowList("a", "b", "c")
        await list.pager.loadMore()
        player.play(list.pager)
        while list.requests.count < 2 { await Task.yield() }
        player.play(tracks("x", "y"))
        list.open()
        await list.pager.loadAll()
        for _ in 0..<20 { await Task.yield() }
        #expect(list.pager.items.count == 3)
        #expect(queued == ["x", "y"])
    }

    @Test func theNextTrackRetriesAPageThatFailed() async {
        let list = SlowList("a", "b", "c", "d")
        await list.pager.loadMore()
        list.open()
        list.isFailing = true
        player.play(list.pager)
        await player.finishLoadingRest()
        #expect(player.isPlaying)
        #expect(queued == ["a", "b"])

        list.isFailing = false
        engine.onEvent?(.finished)
        await player.finishLoadingRest()
        #expect(player.current?.title == "b")
        #expect(queued == ["a", "b", "c", "d"])
    }

    @Test func tracksThatAPageOnScreenLoadedAreNotMissedOrRepeated() async {
        let list = SlowList("a", "b", "c", "d", "e", "f")
        await list.pager.loadMore()
        list.open()
        player.play(list.pager)
        await list.pager.loadAll()
        await player.finishLoadingRest()
        #expect(queued == ["a", "b", "c", "d", "e", "f"])
        #expect(list.requests == [0, 2, 4])
    }

    @Test func thePlaylistIsKnownUntilSimilarMusicStarts() async {
        let favorites = Playlist.favorites(serverID: "s", trackCount: 1)
        player.shuffle(tracks("a"), from: favorites.title, playlist: favorites)
        #expect(player.queue?.currentPlaylist == favorites)
        player.setAutoplay(true)
        await player.finishFindingSimilar()
        #expect(player.queue?.currentPlaylist == favorites)
        player.next()
        #expect(player.current?.title == "x")
        #expect(player.queue?.currentPlaylist == nil)
        player.previous()
        #expect(player.queue?.currentPlaylist == favorites)
        // Something else, such as an album, forgets the playlist.
        player.play(tracks("b"), from: "Album")
        #expect(player.queue?.currentPlaylist == nil)
    }

    private var heard: [String] { player.history.map(\.track.title) }

    @Test func historyHasWhatWasHeard() {
        player.play(tracks("a", "b", "c", "d"))
        #expect(heard.isEmpty)
        listen(to: 10)
        player.next()
        player.next() // b was skipped at once.
        listen(to: 10)
        engine.onEvent?(.finished)
        #expect(heard == ["a", "c"])
        listen(to: 10)
        player.play(tracks("x")) // Another queue goes on with it.
        #expect(heard == ["a", "c", "d"])
        #expect(Set(player.history.map(\.id)).count == 3)
        player.stop()
        #expect(heard.isEmpty)
    }

    @Test func repeatingATrackIsInTheHistoryOnce() {
        player.play(tracks("a", "b"))
        player.setRepeatMode(.one)
        for _ in 0..<3 {
            listen(to: 100)
            engine.onEvent?(.finished)
        }
        #expect(heard == ["a"])
    }

    @Test func historyHasALimit() {
        player.play((0...Player.historyLimit + 5).flatMap { tracks("\($0)") })
        for _ in 0..<Player.historyLimit + 5 {
            listen(to: 3)
            player.next()
        }
        #expect(player.history.count == Player.historyLimit)
        #expect(heard.first == "5")
    }

    @Test func playingFromTheHistoryGoesOnWithTheQueue() throws {
        player.play(tracks("a", "b", "c"))
        listen(to: 10)
        player.next()
        listen(to: 10)
        player.playAgain(try #require(player.history.first).id)
        #expect(player.current?.title == "a")
        #expect(heard == ["a", "b"])
        #expect(player.queue?.upNext.map(\.track.title) == ["c"])
        player.next()
        #expect(player.current?.title == "c")
    }

    @Test func playNextStartsOnlyIfThereIsNoQueue() {
        player.playNext(tracks("a", "b"))
        #expect(player.isPlaying)
        #expect(queued == ["a", "b"])
        player.playNext(tracks("n"))
        #expect(queued == ["a", "n", "b"])
        #expect(engine.loaded == ["a"])
        engine.onEvent?(.finished)
        #expect(engine.loaded == ["a", "n"])
    }

    @Test func otherMusicAsksBeforeItClearsTheQueue() {
        player.addToQueue(tracks("a", "b"))
        #expect(engine.loaded == ["a"])
        // Only an album so far, which needs no question.
        player.play(tracks("c", "d"))
        #expect(!player.isAskingToClearQueue)
        player.addToQueue(tracks("n"))
        player.play(tracks("e", "f"))
        #expect(player.isAskingToClearQueue)
        #expect(queued == ["c", "n", "d"])
        player.keepQueue()
        #expect(!player.isAskingToClearQueue)
        #expect(engine.loaded == ["a", "c"])
        player.play(tracks("e", "f"))
        player.clearQueueAndPlay()
        #expect(!player.isAskingToClearQueue)
        #expect(queued == ["e", "f"])
        #expect(engine.loaded == ["a", "c", "e"])
        // Nothing is lost once the queued songs have played.
        player.addToQueue(tracks("n"))
        player.next()
        player.play(tracks("g"))
        #expect(player.current?.title == "g")
        player.addToQueue(tracks("n"))
        player.clearQueue()
        #expect(queued == ["g"])
    }

    @Test func listLoadsOnWhileAskingToClearTheQueue() async {
        let list = SlowList("a", "b", "c")
        await list.pager.loadMore()
        player.play(tracks("x"))
        player.addToQueue(tracks("n"))
        player.play(list.pager)
        list.open()
        await list.pager.loadAll()
        player.clearQueueAndPlay()
        await player.finishLoadingRest()
        #expect(queued == ["a", "b", "c"])
    }

    @Test func playsWithoutAskingAndKeepsQueuedSongs() {
        player.play(tracks("a", "b"))
        player.addToQueue(tracks("n"))
        player.playKeepingAdded(tracks("c", "d", "e"), startingAt: 1)
        #expect(!player.isAskingToClearQueue)
        #expect(player.current?.title == "d")
        #expect(player.queue?.upNext.map(\.track.title) == ["n", "e"])
        #expect(engine.loaded == ["a", "d"])
    }

    @Test func stationKeepsQueuedSongs() async {
        player.play(tracks("a", "b"))
        player.addToQueue(tracks("n"))
        player.startStation()
        await player.finishFindingSimilar()
        #expect(queued == ["a", "n", "x", "y"])
        player.startStation(from: tracks("c")[0])
        #expect(player.isAskingToClearQueue)
        player.clearQueueAndPlay()
        await player.finishFindingSimilar()
        #expect(queued == ["c", "x", "y"])
    }

    @Test func stationReplacesTheQueueWithoutInterrupting() async {
        let playlist = Playlist(id: ItemID(serverID: "s", itemID: "p"), title: "Mix")
        player.play(tracks("a", "b", "c"), startingAt: 1, from: "Mix", playlist: playlist)
        player.setRepeatMode(.all)
        player.startStation()
        await player.finishFindingSimilar()
        #expect(queued == ["b", "x", "y"])
        #expect(player.current?.title == "b")
        #expect(engine.loaded == ["b"])
        #expect(player.isPlaying)
        #expect(player.isAutoplayOn)
        #expect(player.queue?.repeatMode == .off)
        #expect(player.queue?.currentPlaylist == nil)
    }

    @Test func stationFromAnotherTrackPlaysIt() async {
        player.play(tracks("a", "b"))
        player.startStation(from: tracks("c")[0])
        #expect(engine.loaded == ["a", "c"])
        await player.finishFindingSimilar()
        #expect(queued == ["c", "x", "y"])
        // The one that is playing just goes on.
        player.startStation(from: tracks("c")[0])
        await player.finishFindingSimilar()
        #expect(engine.loaded == ["a", "c"])
    }

    @Test func stationKeepsTheQueueIfNothingIsSimilar() async {
        source.hasSimilar.withLock { $0 = false }
        player.play(tracks("a", "b"))
        player.startStation()
        await player.finishFindingSimilar()
        #expect(queued == ["a", "b"])
        #expect(!player.isAutoplayOn)
    }

    @Test func stationIsForgottenOnceAnotherSongPlays() async {
        player.play(tracks("a", "b"))
        player.startStation()
        player.next()
        await player.finishFindingSimilar()
        #expect(queued == ["a", "b"])
        #expect(player.current?.title == "b")
    }

    @Test func similarMusicWaitsForTheWholeList() async {
        let list = SlowList("a", "b", "c")
        await list.pager.loadMore()
        player.play(list.pager)
        player.setAutoplay(true)
        await player.finishFindingSimilar()
        #expect(queued == ["a", "b"])
        list.open()
        await player.finishLoadingRest()
        await player.finishFindingSimilar()
        #expect(queued == ["a", "b", "c", "x", "y"])
    }

    @Test func previousRestartsUnlessTheTrackJustBegan() {
        player.play(tracks("a", "b"), startingAt: 1)
        engine.onEvent?(.time(50))
        player.previous()
        #expect(player.current?.title == "b")
        #expect(player.position == 0)
        player.previous()
        #expect(player.current?.title == "a")
        player.previous()
        #expect(player.current?.title == "a")
        #expect(player.isPlaying)
    }

    @Test func reportsAListenAfterThreeQuarters() async {
        player.play(tracks("a", "b"))
        listen(to: 1.5)
        #expect(await reports().isEmpty)
        listen(from: 1.5, to: 74.5)
        #expect(await reports() == ["started a 2"])
        listen(from: 74.5, to: 99.5)
        engine.onEvent?(.finished)
        // No stop when the track changes.
        #expect(await reports() == ["started a 2", "played a 100", "progress a 75"])
        listen(to: 10)
        player.stop()
        #expect(await reports().suffix(2) == ["started b 2", "ended b 0"])
    }

    @Test func longTracksCountAfterFourMinutes() async {
        var long = tracks("a")
        long[0].duration = .seconds(1000)
        player.play(long)
        listen(to: 500)
        // The last one keeps the server from giving up on the player.
        #expect(await reports() == ["started a 2", "played a 1000", "progress a 480"])
    }

    @Test func skippedPartsAndTracksDoNotCount() async {
        player.play(tracks("a", "b", "c"))
        listen(to: 1)
        player.next()
        listen(to: 10)
        player.seek(to: 80)
        listen(from: 80, to: 99.5)
        engine.onEvent?(.finished)
        #expect(await reports() == ["started b 2", "progress b 80"])
        // The server still shows the track before.
        player.stop()
        #expect(await reports().last == "ended b 0")
    }

    @Test func goingBackToTheBeginningIsANewListen() async {
        player.play(tracks("a"))
        listen(to: 60)
        player.seek(to: 0)
        listen(to: 60)
        #expect(await reports() == ["started a 2", "progress a 0"])
        listen(from: 60, to: 80)
        player.seek(to: 0)
        listen(to: 80)
        #expect(await reports().filter { !$0.hasPrefix("progress") }
            == ["started a 2", "played a 100", "started a 2", "played a 100"])
    }

    @Test func reportsPausingAndResuming() async {
        player.play(tracks("a"))
        player.pause()
        player.resume()
        #expect(await reports().isEmpty)
        listen(to: 10)
        player.pause()
        #expect(await reports() == ["started a 2", "progress a 10 paused"])
        player.resume()
        #expect(await reports().last == "progress a 10")
    }

    @Test func retryingAfterAFailureIsTheSameListen() async {
        player.play(tracks("a"))
        listen(to: 50)
        engine.onEvent?(.failed(Broken()))
        #expect(await reports() == ["started a 2", "ended a 0"])
        player.resume()
        listen(from: 50, to: 80)
        #expect(await reports().dropFirst(2) == ["progress a 50", "played a 100", "progress a 75"])
    }

    @Test func pausedReportingKeepsPlaysPrivate() async {
        player.play(tracks("a", "b", "c"))
        listen(to: 10)
        settings.reportsPlays = false
        player.applySettings()
        listen(from: 10, to: 99.5)
        engine.onEvent?(.finished)
        listen(to: 50)
        // Turning it back on does not reveal what already plays.
        settings.reportsPlays = true
        player.applySettings()
        listen(from: 50, to: 99.5)
        #expect(await reports() == ["started a 2", "ended a 0"])
        engine.onEvent?(.finished)
        listen(to: 5)
        #expect(await reports().last == "started c 2")
        #expect(player.history.map(\.track.title) == ["a", "b"]) // This one stays on the device.
    }

    @Test func qualityDependsOnTheNetwork() {
        settings.wifiQuality = .kbps320
        settings.cellularQuality = .kbps128
        player.play(tracks("a", "b"))
        device.isCellular = true
        player.next()
        #expect(source.qualities.withLock { $0 } == [.kbps320, .kbps128])

        let details = TrackDetails(bitrate: 900_000, hasLyrics: false, isFavorite: false)
        #expect(player.bitrate(of: details) == nil) // The server has not said yet.
        engine.onEvent?(.converted(bitrate: 128_000))
        #expect(player.bitrate(of: details) == 128_000)
        settings.cellularQuality = .original
        player.previous()
        #expect(player.bitrate(of: details) == 900_000)
    }

    @Test func cellularCanBeOff() {
        settings.allowsCellular = false
        device.isCellular = true
        player.play(tracks("a"))
        #expect(player.failure as? PlaybackError == .cellularIsOff)
        #expect(engine.loaded.isEmpty && !player.isPlaying)
        device.isCellular = false
        player.resume()
        #expect(player.failure == nil && player.isPlaying)

        device.isCellular = true
        engine.onEvent?(.failed(Broken()))
        #expect(player.failure as? PlaybackError == .cellularIsOff)
    }

    @Test func filesPlayInsteadOfStreamsWhenNeeded() {
        device.files = ["a"]
        player.play(tracks("a"))
        #expect(engine.loaded == ["a"]) // Streaming comes first.
        settings.prefersDownloads = true
        player.play(tracks("a"))
        #expect(engine.loaded.last == "file-a")
        #expect(player.bitrate(of: TrackDetails(bitrate: 900_000, hasLyrics: false, isFavorite: false)) == 96_000)

        settings.prefersDownloads = false
        device.isOffline = true
        player.play(tracks("a"))
        #expect(engine.loaded.last == "file-a")
        device.isOffline = false
        device.isCellular = true
        settings.allowsCellular = false
        player.play(tracks("a"))
        #expect(engine.loaded.last == "file-a" && player.failure == nil)
    }

    @Test func aFileTakesOverFromABrokenStream() async {
        device.files = ["a"]
        player.play(tracks("a", "b"))
        listen(to: 42)
        engine.isPlaying = false // The engine stops before it says why.
        engine.onEvent?(.playingChanged)
        engine.onEvent?(.failed(Broken()))
        #expect(engine.loaded == ["a", "file-a"])
        #expect(engine.startPosition == 42)
        #expect(player.isPlaying && player.failure == nil)
        #expect(await reports().filter { $0.hasPrefix("started") }.count == 1)
        engine.onEvent?(.failed(Broken())) // Nothing is left to fall back to.
        #expect(player.failure is Broken)
        player.next()
        engine.onEvent?(.failed(Broken()))
        #expect(player.failure is Broken)
    }

    @Test func aFileTakesOverFromAStreamThatStandsStill() async throws {
        device.files = ["a"]
        player.play(tracks("a"))
        for _ in 0..<100 where engine.loaded.count == 1 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(engine.loaded == ["a", "file-a"])

        player.play(tracks("a"))
        player.pause()
        try await Task.sleep(for: .milliseconds(200))
        #expect(engine.loaded == ["a", "file-a", "a"]) // It is not supposed to move.
    }

    @Test func offlineSkipsWhatIsNotDownloaded() {
        device.files = ["a", "c"]
        device.isOffline = true
        player.play(tracks("a", "b", "c", "d"))
        engine.onEvent?(.finished)
        #expect(engine.loaded == ["file-a", "file-c"])
        engine.onEvent?(.finished)
        #expect(engine.loaded.last == "d") // Nothing left, so this shows why it stops.
    }

    @Test func volumeLevelingOnlyTurnsDown() {
        var songs = tracks("loud", "quiet", "unknown")
        songs[0].volumeGain = -20
        songs[1].volumeGain = 6
        player.play(songs)
        #expect(engine.volume == 1)
        settings.levelsVolume = true
        player.applySettings()
        #expect(abs(engine.volume - 0.1) < 0.001)
        player.next()
        #expect(engine.volume == 1)
        player.next()
        #expect(engine.volume == 1)
    }

    @Test func autoplayCanStartOn() async {
        settings.autoplay = true
        let player = Player(engine: engine, source: source, settings: settings)
        player.play(tracks("a"))
        await player.finishFindingSimilar()
        #expect(player.queue?.upNext.map(\.track.title) == ["x", "y"])
    }

    @Test func sleepsAfterATime() async throws {
        player.play(tracks("a"))
        player.sleep(after: .milliseconds(20))
        #expect(player.sleepTimer != nil && player.isPlaying)
        for _ in 0..<100 where player.isPlaying { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!player.isPlaying)
        #expect(player.sleepTimer == nil)

        player.resume()
        player.sleep(after: .milliseconds(20))
        player.cancelSleepTimer()
        try await Task.sleep(for: .milliseconds(100))
        #expect(player.isPlaying)
    }

    @Test func sleepsAtTheEndOfASong() {
        player.play(tracks("a", "b"))
        player.sleepAtEndOfSong()
        engine.onEvent?(.finished)
        #expect(!player.isPlaying)
        #expect(player.current?.title == "b") // ready for the morning
        #expect(engine.loaded == ["a"])
        #expect(player.sleepTimer == nil)
        player.resume()
        engine.onEvent?(.finished)
        #expect(engine.loaded == ["a", "b"])
    }

    @Test func pauseFromOutsideIsNoticed() {
        player.play(tracks("a"))
        engine.isPlaying = false
        engine.onEvent?(.playingChanged)
        #expect(!player.isPlaying)
        player.togglePlaying()
        #expect(player.isPlaying)
        #expect(engine.loaded == ["a"])
    }

    @Test func failureKeepsThePositionForRetry() async {
        player.play(tracks("a", "b"))
        engine.onEvent?(.time(42))
        engine.onEvent?(.failed(Broken()))
        #expect(player.failure is Broken)
        #expect(!player.isPlaying)
        engine.onEvent?(.finished) // late, must not skip ahead
        #expect(player.current?.title == "a")

        player.resume()
        #expect(engine.startPosition == 42)
        #expect(player.failure == nil)
        #expect(player.isPlaying)
    }

    @Test func audioThatCannotStartIsAFailure() async {
        engine.playError = Broken()
        player.play(tracks("a"))
        #expect(player.failure is Broken)
        #expect(!player.isPlaying)
        #expect(await reports().isEmpty)
    }

    @Test func seekingStaysInsideTheTrack() {
        player.seek(to: 5)
        #expect(player.position == 0)
        player.play(tracks("a"))
        player.seek(to: 500)
        #expect(player.position == 100)
        player.seek(to: -5)
        #expect(player.position == 0)
    }

    @Test func stoppingClearsEverything() async {
        player.play(tracks("a", "b"))
        player.stop()
        #expect(player.queue == nil)
        #expect(!engine.isPlaying)
        #expect(await reports().isEmpty)
        player.shuffle([])
        #expect(player.queue == nil)
    }

    @Test func displayHearsAboutFavorites() {
        final class Display: NowPlayingDisplay {
            var favorites: [Bool?] = []
            func update(from player: Player) { favorites.append(player.current?.isFavorite) }
        }
        let display = Display()
        player.play(tracks("a", "b"))
        player.display = display
        for (name, isFavorite) in [("a", true), ("b", true), ("a", false)] {
            player.setFavorite(isFavorite, for: ItemID(serverID: "s", itemID: name))
        }
        // Not for a track that is not playing.
        #expect(display.favorites == [true, false])
    }
}
