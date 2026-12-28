import Foundation
import Observation

/// Shows what is playing outside the app, such as on the lock screen.
@MainActor
public protocol NowPlayingDisplay: AnyObject {
    /// Called when anything but the regular passing of time changes.
    func update(from player: Player)
}

public enum PlaybackError: Error {
    /// The device is on a cellular network, which the settings do not allow for music.
    case cellularIsOff
}

/// When playback pauses by itself.
public enum SleepTimer: Equatable, Sendable {
    case at(Date)
    case endOfSong
}

/// What the player needs to know about the device.
@MainActor
public struct PlaybackConditions {
    public var isCellular: () -> Bool = { false }
    public var isOffline: () -> Bool = { false }
    /// The downloaded file of a song, if there is one.
    public var localAudio: (ItemID) -> LocalAudio? = { _ in nil }

    public init() {}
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

    /// A track that was played before the current one.
    public struct Heard: Identifiable, Sendable {
        /// Tells apart two plays of the same track.
        public let id: Int
        public let track: Track
    }

    /// Oldest first, also from earlier queues. Leaves out tracks that were skipped at once.
    public private(set) var history: [Heard] = []

    /// Whether similar music follows once the queue ends. Cannot be combined with repeating.
    public private(set) var isAutoplayOn: Bool

    public private(set) var sleepTimer: SleepTimer?

    /// Starts other music, once the user agrees to lose the songs that they added to the queue.
    private var waiting: (() -> Void)?
    /// Whether to ask the user about that. Answer with `clearQueueAndPlay` or `keepQueue`.
    public var isAskingToClearQueue: Bool { waiting != nil }

    /// What the current track was loaded with.
    private var quality = StreamingQuality.original
    /// What the server converts the current track to. Nil if it does not, or while that is not known.
    private var convertedBitrate: Int?
    /// The file that plays, if the current track is not streamed.
    private var local: LocalAudio?

    @ObservationIgnored public weak var display: (any NowPlayingDisplay)?

    private let engine: any AudioEngine
    private let source: any PlaybackSource
    private let reporter: PlayReporter
    private let settings: AppSettings
    private let conditions: PlaybackConditions
    /// How long a stream may stand still before a downloaded file takes over.
    private let streamPatience: Duration
    @ObservationIgnored private var watchingStream: Task<Void, Never>?
    /// What the user asked for. An engine that fails no longer knows.
    @ObservationIgnored private var wantsToPlay = false
    @ObservationIgnored private var sleeping: Task<Void, Never>?
    /// Whether the engine has the current track loaded.
    @ObservationIgnored private var isLoaded = false
    /// The track that the reporter knows about.
    @ObservationIgnored private var begun: Track?
    @ObservationIgnored private var findingSimilar: Task<Void, Never>?
    /// The list being played while the queue does not have all of it yet, and how many of its tracks were added.
    @ObservationIgnored private var rest: (list: Pager<Track>, added: Int)?
    @ObservationIgnored private var loadingRest: Task<Void, Never>?

    /// More similar tracks are fetched when fewer than this are left.
    private static let similarReserve = 5
    static let historyLimit = 100

    public init(
        engine: any AudioEngine, source: any PlaybackSource, settings: AppSettings = AppSettings(),
        conditions: PlaybackConditions = PlaybackConditions(), streamPatience: Duration = .seconds(8)
    ) {
        self.engine = engine
        self.source = source
        self.settings = settings
        self.conditions = conditions
        self.streamPatience = streamPatience
        isAutoplayOn = settings.autoplay
        reporter = PlayReporter(source: source, settings: settings)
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

    /// The bitrate that the current track really plays at. Nil while that is not known.
    public func bitrate(of details: TrackDetails) -> Int? {
        if let local { return local.bitrate }
        return convertedBitrate ?? (quality.converts(details) ? nil : details.bitrate)
    }

    /// Call after a change of the settings for volume or reports. The quality only changes with the next track.
    public func applySettings() {
        if let current { engine.volume = volume(for: current) }
        if !settings.reportsPlays { reporter.end() }
    }

    // MARK: Controls

    /// - Parameters:
    ///   - source: The name of the album, playlist or list that the tracks are from.
    ///   - playlist: The playlist itself, if it is one.
    public func play(_ tracks: [Track], startingAt index: Int = 0, from source: String? = nil, playlist: Playlist? = nil) {
        start(PlayQueue(tracks, startingAt: index, from: source, playlist: playlist))
    }

    /// Starts at once with what the list has loaded so far. The rest joins the queue as it loads.
    public func play(_ list: Pager<Track>, startingAt index: Int = 0, from source: String? = nil, playlist: Playlist? = nil) {
        start(PlayQueue(list.items, startingAt: index, from: source, playlist: playlist), continuingWith: list)
    }

    /// For when the user cannot be asked about the songs that they added to the queue: those stay, and come next.
    public func playKeepingAdded(_ tracks: [Track], startingAt index: Int = 0, from source: String? = nil) {
        guard var new = PlayQueue(tracks, startingAt: index, from: source) else { return }
        new.addToQueue(queue?.added ?? [])
        waiting = nil
        replaceQueue(with: new, continuingWith: nil)
    }

    public func shuffle(_ tracks: [Track], from source: String? = nil, playlist: Playlist? = nil) {
        start(Self.shuffled(tracks, from: source, playlist: playlist))
    }

    /// Starts at once with what the list has loaded so far. The rest is mixed in as it loads.
    public func shuffle(_ list: Pager<Track>, from source: String? = nil, playlist: Playlist? = nil) {
        start(Self.shuffled(list.items, from: source, playlist: playlist), continuingWith: list)
    }

    private static func shuffled(_ tracks: [Track], from source: String?, playlist: Playlist?) -> PlayQueue? {
        guard !tracks.isEmpty else { return nil }
        var queue = PlayQueue(tracks, startingAt: .random(in: tracks.indices), from: source, playlist: playlist)
        queue?.setShuffled(true)
        return queue
    }

    public func resume() {
        guard queue != nil, !isPlaying else { return }
        // It may have run out while the app was suspended. Playing now is a choice to go on.
        if case .at(let date) = sleepTimer, date <= .now { cancelSleepTimer() }
        guard isLoaded else { return startCurrent(at: position, isRetry: failure != nil) }
        wantsToPlay = true
        do {
            failure = nil
            try engine.play()
        } catch {
            fail(error)
        }
        syncPlaying()
    }

    public func pause() {
        wantsToPlay = false
        engine.pause()
        syncPlaying()
    }

    public func togglePlaying() {
        isPlaying ? pause() : resume()
    }

    public func next() {
        if advance() { startCurrent() }
    }

    /// Moves to the next track. While offline, that is the next one with a file, if there is any.
    private func advance() -> Bool {
        if conditions.isOffline(), let playable = queue?.upNext.first(where: { conditions.localAudio($0.track.id) != nil }) {
            queue?.move(to: playable.id)
            return true
        }
        return queue?.moveToNext() == true
    }

    /// Goes back to the start of the track first, unless it has only just begun.
    public func previous() {
        guard queue?.hasPrevious == true, position < 3 else { return seek(to: 0) }
        _ = queue?.moveToPrevious()
        startCurrent()
    }

    public func skip(to entry: PlayQueue.Entry.ID) {
        guard queue != nil else { return }
        queue?.skip(to: entry)
        startCurrent()
    }

    /// Plays a track from the history. The queue goes on after it.
    public func playAgain(_ id: Heard.ID) {
        guard queue != nil, let heard = history.first(where: { $0.id == id }) else { return }
        queue?.addNext([heard.track])
        next()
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

    public func sleep(after duration: Duration) {
        cancelSleepTimer()
        sleepTimer = .at(.now + duration / .seconds(1))
        sleeping = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            cancelSleepTimer()
            pause()
        }
    }

    public func sleepAtEndOfSong() {
        cancelSleepTimer()
        sleepTimer = .endOfSong
    }

    public func cancelSleepTimer() {
        sleeping?.cancel()
        sleeping = nil
        sleepTimer = nil
    }

    /// Puts tracks right after the current one, or plays them if there is none.
    public func playNext(_ tracks: [Track]) {
        guard queue != nil else { return play(tracks) }
        queue?.addNext(tracks)
        display?.update(from: self)
    }

    /// Puts tracks after those that the user added before, but ahead of the rest of the album or playlist. Plays them
    /// if there is no current track.
    public func addToQueue(_ tracks: [Track]) {
        guard queue != nil else { return play(tracks) }
        queue?.addToQueue(tracks)
        display?.update(from: self)
    }

    /// Removes the songs that the user added. The album or playlist goes on.
    public func clearQueue() {
        queue?.removeAdded()
        display?.update(from: self)
    }

    public func clearQueueAndPlay() {
        let play = waiting
        waiting = nil
        play?()
    }

    public func keepQueue() {
        waiting = nil
    }

    /// Plays similar music after the current track, which goes on without interruption, instead of the album or
    /// playlist. Songs that the user added still come first. Changes nothing if there is no similar music.
    public func startStation() {
        guard let entry = queue?.current else { return }
        cancelFindingSimilar()
        findingSimilar = Task {
            let tracks = try? await source.similarTracks(to: entry.track.id, limit: 25)
            guard !Task.isCancelled else { return }
            findingSimilar = nil
            // The queue may have moved on in the meantime.
            guard let tracks, tracks.contains(where: { $0.id != entry.track.id }),
                  let track = current, track.id == entry.track.id else { return findSimilar() }
            cancelLoadingRest()
            isAutoplayOn = true
            let added = queue?.added ?? []
            queue = PlayQueue([track])
            queue?.addToQueue(added)
            queue?.addSimilar(tracks)
            display?.update(from: self)
        }
    }

    /// Plays a track, unless it is playing already, and similar music after it.
    public func startStation(from track: Track) {
        guard current?.id != track.id else { return startStation() }
        start(PlayQueue([track])) { [weak self] in self?.startStation() }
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
        cancelSleepTimer()
        waiting = nil
        queue = nil
        history = []
        begun = nil
        position = 0
        isPlaying = false
        failure = nil
        display?.update(from: self)
    }

    // MARK: Playing the current track

    /// Asks first if this would lose songs that the user added to the queue.
    /// - Parameters:
    ///   - list: Where the tracks in the queue are from, if there may be more to load.
    ///   - then: Called once the new queue plays.
    private func start(
        _ new: PlayQueue?, continuingWith list: Pager<Track>? = nil, then: @escaping () -> Void = {}
    ) {
        guard let new else { return }
        guard queue?.added.isEmpty != false else {
            return waiting = { [weak self] in
                self?.replaceQueue(with: new, continuingWith: list)
                then()
            }
        }
        waiting = nil
        replaceQueue(with: new, continuingWith: list)
        then()
    }

    private func replaceQueue(with new: PlayQueue, continuingWith list: Pager<Track>?) {
        cancelFindingSimilar()
        cancelLoadingRest()
        // The list may have loaded more while the user was asked.
        if let list, list.nextOffset != nil || list.items.count > new.entries.count {
            rest = (list, new.entries.count)
        }
        let repeatMode = queue?.repeatMode ?? .off
        queue = new
        queue?.repeatMode = repeatMode
        startCurrent()
    }

    /// - Parameters:
    ///   - isRetry: Continues the same play after a failure, so that it is not counted twice.
    ///   - usesFile: Plays a downloaded file, if there is one, because streaming did not work.
    private func startCurrent(at position: TimeInterval = 0, isRetry: Bool = false, usesFile: Bool = false) {
        guard let track = current else { return }
        self.position = position
        failure = nil
        isLoaded = true
        wantsToPlay = true
        if !isRetry {
            remember()
            begun = track
            reporter.begin(track)
        }
        do {
            let isCellular = conditions.isCellular()
            let isBlocked = isCellular && !settings.allowsCellular
            let file = conditions.localAudio(track.id)
            local = usesFile || settings.prefersDownloads || isBlocked || conditions.isOffline() ? file : nil
            if local == nil, isBlocked { throw PlaybackError.cellularIsOff }
            quality = isCellular ? settings.cellularQuality : settings.wifiQuality
            convertedBitrate = nil
            engine.volume = volume(for: track)
            engine.load(
                local?.url ?? source.streamURL(for: track.id, quality: quality), at: position,
                allowsCellular: settings.allowsCellular
            )
            watchStream(hasFile: file != nil)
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

    /// Lets a downloaded file take over if the stream stands still. The system can wait for a server for a minute, or
    /// without an end.
    private func watchStream(hasFile: Bool) {
        watchingStream?.cancel()
        guard local == nil, hasFile else { return watchingStream = nil }
        watchingStream = Task {
            var last = position
            while (try? await Task.sleep(for: streamPatience)) != nil {
                if isLoaded, isPlaying, position == last {
                    return startCurrent(at: position, isRetry: true, usesFile: true)
                }
                last = position
            }
        }
    }

    /// Only makes loud songs quieter, because making quiet ones louder could distort them.
    private func volume(for track: Track) -> Float {
        guard settings.levelsVolume, let gain = track.volumeGain else { return 1 }
        return Float(min(pow(10, gain / 20), 1))
    }

    /// Moves the last track to the history, once another one takes its place.
    private func remember() {
        // Repeating a track does not fill the history with it.
        guard let begun, reporter.wasHeard, history.last?.track.id != begun.id else { return }
        history.append(Heard(id: (history.last?.id ?? -1) + 1, track: begun))
        if history.count > Self.historyLimit { history.removeFirst() }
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
        watchingStream?.cancel()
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
        case .converted(let bitrate):
            convertedBitrate = bitrate
        case .failed(let error):
            if local == nil, wantsToPlay, let current, conditions.localAudio(current.id) != nil {
                return startCurrent(at: position, isRetry: true, usesFile: true)
            }
            // After losing Wi-Fi, the rest of the track may not load over cellular.
            fail(!settings.allowsCellular && conditions.isCellular() ? PlaybackError.cellularIsOff : error)
        }
    }

    private func finishCurrent() {
        reporter.finish()
        let hasNext = queue?.repeatMode == .one || advance()
        let sleeps = sleepTimer == .endOfSong
        if sleeps { cancelSleepTimer() }
        if hasNext, !sleeps {
            startCurrent()
        } else {
            // Ready to play the next track, or the last one again if there is none.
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
