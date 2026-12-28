import Foundation
import Observation

/// Shows what is playing outside the app, such as on the lock screen.
@MainActor
public protocol NowPlayingDisplay: AnyObject {
    /// Called when anything but the regular passing of time changes.
    func update(from player: Player)
}

/// Plays a queue of tracks and reports each play to the server.
@MainActor @Observable
public final class Player {
    /// Nil when nothing has been played yet.
    public private(set) var queue: PlayQueue?
    public private(set) var isPlaying = false
    /// Seconds into the current track.
    public private(set) var position: TimeInterval = 0
    /// Why playback stopped. Playing again retries.
    public private(set) var failure: (any Error)?

    /// Whether similar music follows once the queue ends. Cannot be combined with repeating.
    public private(set) var isAutoplayOn = false

    @ObservationIgnored public weak var display: (any NowPlayingDisplay)?

    private let engine: any AudioEngine
    private let source: any PlaybackSource
    private let reporter: PlayReporter
    /// Whether the engine has the current track loaded.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var findingSimilar: Task<Void, Never>?
    /// The list being played while the queue does not have all of it yet, and how many of its tracks were added.
    @ObservationIgnored private var rest: (list: Pager<Track>, added: Int)?
    @ObservationIgnored private var loadingRest: Task<Void, Never>?

    /// More similar tracks are fetched when fewer than this are left.
    private static let similarReserve = 5

    public init(engine: any AudioEngine, source: any PlaybackSource) {
        self.engine = engine
        self.source = source
        reporter = PlayReporter(source: source)
        engine.onEvent = { [weak self] in self?.handle($0) }
    }

    public var current: Track? { queue?.current.track }

    public var duration: TimeInterval {
        guard let duration = current?.duration else { return 0 }
        return duration / .seconds(1)
    }

    /// Like `position`, but up to date at every moment. Does not tell when it changes.
    public var exactPosition: TimeInterval {
        isLoaded ? engine.exactPosition ?? position : position
    }

    // MARK: Controls

    /// - Parameter source: The name of the album, playlist or list that the tracks are from.
    public func play(_ tracks: [Track], startingAt index: Int = 0, from source: String? = nil) {
        start(PlayQueue(tracks, startingAt: index, from: source))
    }

    /// Starts at once with what the list has loaded so far. The rest joins the queue as it loads.
    public func play(_ list: Pager<Track>, startingAt index: Int = 0, from source: String? = nil) {
        start(PlayQueue(list.items, startingAt: index, from: source), continuingWith: list)
    }

    public func shuffle(_ tracks: [Track], from source: String? = nil) {
        start(Self.shuffled(tracks, from: source))
    }

    /// Starts at once with what the list has loaded so far. The rest is mixed in as it loads.
    public func shuffle(_ list: Pager<Track>, from source: String? = nil) {
        start(Self.shuffled(list.items, from: source), continuingWith: list)
    }

    private static func shuffled(_ tracks: [Track], from source: String?) -> PlayQueue? {
        guard !tracks.isEmpty else { return nil }
        var queue = PlayQueue(tracks, startingAt: .random(in: tracks.indices), from: source)
        queue?.setShuffled(true)
        return queue
    }

    public func resume() {
        guard queue != nil, !isPlaying else { return }
        guard isLoaded else { return startCurrent(at: position, isRetry: failure != nil) }
        do {
            failure = nil
            try engine.play()
        } catch {
            fail(error)
        }
        syncPlaying()
    }

    public func pause() {
        engine.pause()
        syncPlaying()
    }

    public func togglePlaying() {
        isPlaying ? pause() : resume()
    }

    public func next() {
        guard queue?.hasNext == true else { return }
        _ = queue?.moveToNext()
        startCurrent()
    }

    /// Goes back to the start of the track first, unless it has only just begun.
    public func previous() {
        guard queue?.hasPrevious == true, position < 3 else { return seek(to: 0) }
        _ = queue?.moveToPrevious()
        startCurrent()
    }

    public func skip(to entry: PlayQueue.Entry.ID) {
        guard queue != nil else { return }
        queue?.move(to: entry)
        startCurrent()
    }

    public func seek(to position: TimeInterval) {
        guard queue != nil else { return }
        self.position = min(max(position, 0), duration)
        if isLoaded {
            engine.seek(to: self.position)
            reporter.seek(to: self.position, isPaused: !isPlaying)
        }
        display?.update(from: self)
    }

    public func setShuffled(_ shuffled: Bool) {
        queue?.setShuffled(shuffled)
        display?.update(from: self)
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        if mode != .off { setAutoplay(false) }
        queue?.repeatMode = mode
        display?.update(from: self)
    }

    public func setAutoplay(_ isOn: Bool) {
        isAutoplayOn = isOn
        if isOn {
            queue?.repeatMode = .off
            findSimilar()
        } else {
            cancelFindingSimilar()
            queue?.removeSimilar()
        }
        display?.update(from: self)
    }

    /// Moves a track that is still to come. Positions count from the next track.
    public func moveUpNext(from source: Int, to destination: Int) {
        queue?.moveUpNext(from: source, to: destination)
    }

    /// Only updates the queue. Telling the server is up to the caller.
    public func setFavorite(_ isFavorite: Bool, for id: ItemID) {
        queue?.setFavorite(isFavorite, for: id)
        if current?.id == id { display?.update(from: self) }
    }

    /// Ends playback and clears the queue.
    public func stop() {
        unload()
        cancelFindingSimilar()
        cancelLoadingRest()
        queue = nil
        position = 0
        isPlaying = false
        failure = nil
        display?.update(from: self)
    }

    // MARK: Playing the current track

    /// - Parameter list: Where the tracks in the queue are from, if there may be more to load.
    private func start(_ new: PlayQueue?, continuingWith list: Pager<Track>? = nil) {
        guard var new else { return }
        cancelFindingSimilar()
        cancelLoadingRest()
        if let list, list.nextOffset != nil { rest = (list, list.items.count) }
        new.repeatMode = queue?.repeatMode ?? .off
        queue = new
        startCurrent()
    }

    /// - Parameter isRetry: Continues the same play after a failure, so that it is not counted twice.
    private func startCurrent(at position: TimeInterval = 0, isRetry: Bool = false) {
        guard let track = current else { return }
        self.position = position
        failure = nil
        isLoaded = true
        if !isRetry { reporter.begin(track) }
        engine.load(source.streamURL(for: track.id), at: position)
        do {
            try engine.play()
            isPlaying = true
            if isRetry { reporter.progress(at: position, isPaused: false) }
            display?.update(from: self)
        } catch {
            fail(error)
        }
        loadRest()
        findSimilar()
    }

    private func loadRest() {
        guard let list = rest?.list, loadingRest == nil else { return }
        loadingRest = Task {
            repeat {
                await list.loadMore()
                guard !Task.isCancelled else { return }
                addLoaded()
            } while list.nextOffset != nil && list.failure == nil
            loadingRest = nil
            // If a page failed, the next track tries again.
            if list.nextOffset == nil { rest = nil }
            findSimilar()
        }
    }

    /// Goes by what the list holds, because a page on screen can load more of it too.
    private func addLoaded() {
        guard let (list, added) = rest, list.items.count > added else { return }
        queue?.addChosen(Array(list.items[added...]))
        rest?.added = list.items.count
        display?.update(from: self)
    }

    private func cancelLoadingRest() {
        loadingRest?.cancel()
        loadingRest = nil
        rest = nil
    }

    private func findSimilar() {
        // Similar tracks come after the whole list.
        guard isAutoplayOn, rest == nil, findingSimilar == nil, let queue, let last = queue.entries.last,
              queue.upNext.count(where: \.isAutoplay) < Self.similarReserve
        else { return }
        findingSimilar = Task {
            // If this fails, the next track tries again.
            let tracks = try? await source.similarTracks(to: last.track.id, limit: 25)
            guard !Task.isCancelled else { return }
            findingSimilar = nil
            self.queue?.addSimilar(tracks ?? [])
            display?.update(from: self)
        }
    }

    private func cancelFindingSimilar() {
        findingSimilar?.cancel()
        findingSimilar = nil
    }

    private func unload() {
        isLoaded = false
        engine.stop()
        reporter.end()
    }

    private func fail(_ error: any Error) {
        unload()
        isPlaying = false
        failure = error
        display?.update(from: self)
    }

    private func handle(_ event: AudioEngineEvent) {
        // Events can still arrive for audio that has been unloaded.
        guard isLoaded else { return }
        switch event {
        case .time(let time):
            position = time
            reporter.advance(to: time)
        case .playingChanged:
            syncPlaying()
        case .finished:
            finishCurrent()
        case .failed(let error):
            fail(error)
        }
    }

    private func finishCurrent() {
        reporter.finish()
        if queue?.repeatMode == .one || queue?.moveToNext() == true {
            startCurrent()
        } else {
            // Stay on the last track, ready to play it again.
            unload()
            position = 0
            isPlaying = false
            display?.update(from: self)
        }
    }

    private func syncPlaying() {
        guard isLoaded, isPlaying != engine.isPlaying else { return }
        isPlaying = engine.isPlaying
        reporter.progress(at: position, isPaused: !isPlaying)
        display?.update(from: self)
    }

    func finishLoadingRest() async {
        await loadingRest?.value
    }

    func finishFindingSimilar() async {
        await findingSimilar?.value
    }

    /// Lets tests wait for the server to know everything.
    func finishReporting() async {
        await reporter.finishSending()
    }
}
