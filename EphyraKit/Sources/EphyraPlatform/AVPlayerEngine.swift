#if os(iOS)
import AVFoundation
import EphyraCore

public final class AVPlayerEngine: AudioEngine {
    public var onEvent: ((AudioEngineEvent) -> Void)?

    private let player = AVPlayer()
    private var statusObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var itemObservation: NSKeyValueObservation?
    private var notifications: [any NSObjectProtocol] = []
    /// What the user asked for, which an interruption does not change.
    private var wantsToPlay = false
    /// Until a seek completes, the player still reports the old time.
    private var pendingSeeks = 0

    public init() {
        // The queue decides what happens at the end. Pausing first would briefly look like the user did it.
        player.actionAtItemEnd = .none

        // `@Sendable` closures below may run on any thread.
        statusObservation = player.observe(\.timeControlStatus) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.onEvent?(.playingChanged) }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.pendingSeeks == 0, self.isPlaying, time.seconds.isFinite else { return }
                self.onEvent?(.time(time.seconds))
            }
        }
        observe(AVPlayerItem.didPlayToEndTimeNotification) { engine, note in
            guard note.object == engine.player.currentItem.map(ObjectIdentifier.init) else { return }
            engine.onEvent?(.finished)
        }
        observe(AVPlayerItem.failedToPlayToEndTimeNotification) { engine, note in
            guard note.object == engine.player.currentItem.map(ObjectIdentifier.init) else { return }
            engine.onEvent?(.failed(engine.player.currentItem?.error ?? URLError(.networkConnectionLost)))
        }
        observe(AVPlayerItem.newAccessLogEntryNotification) { engine, note in
            guard let item = engine.player.currentItem, note.object == ObjectIdentifier(item),
                  // Only audio that the server converts comes with an announced bitrate.
                  let bitrate = item.accessLog()?.events.last?.indicatedBitrate, bitrate > 0 else { return }
            engine.onEvent?(.converted(bitrate: Int(bitrate)))
        }
        observe(AVAudioSession.interruptionNotification) { engine, note in
            // The system pauses playback itself when an interruption begins.
            guard note.interruption == .ended, note.shouldResume, engine.wantsToPlay else { return }
            try? engine.play()
        }
        observe(AVAudioSession.routeChangeNotification) { engine, note in
            // Headphones were unplugged: do not carry on through the speaker.
            if note.routeChange == .oldDeviceUnavailable {
                engine.pause()
                engine.onEvent?(.playingChanged)
            }
        }
    }

    isolated deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        notifications.forEach(NotificationCenter.default.removeObserver)
    }

    public var isPlaying: Bool {
        player.timeControlStatus != .paused
    }

    public var exactPosition: TimeInterval? {
        let time = player.currentTime().seconds
        return pendingSeeks == 0 && time.isFinite ? time : nil
    }

    public var volume: Float {
        get { player.volume }
        set { player.volume = newValue }
    }

    public func load(_ url: URL, at position: TimeInterval, allowsCellular: Bool) {
        let item = AVPlayerItem(
            asset: AVURLAsset(url: url, options: [AVURLAssetAllowsCellularAccessKey: allowsCellular])
        )
        itemObservation = item.observe(\.status) { @Sendable [weak self] item, _ in
            guard item.status == .failed else { return }
            let error = item.error ?? URLError(.cannotDecodeContentData)
            let id = ObjectIdentifier(item)
            Task { @MainActor in
                guard let self, self.player.currentItem.map(ObjectIdentifier.init) == id else { return }
                self.onEvent?(.failed(error))
            }
        }
        player.replaceCurrentItem(with: item)
        if position > 0 {
            seek(to: position)
        }
    }

    public func play() throws {
        // The playback category, with the audio background mode, keeps sound going when locked.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        wantsToPlay = true
        player.play()
    }

    public func pause() {
        wantsToPlay = false
        player.pause()
    }

    public func seek(to position: TimeInterval) {
        pendingSeeks += 1
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) { @Sendable [weak self] _ in
            Task { @MainActor in self?.pendingSeeks -= 1 }
        }
    }

    public func stop() {
        pause()
        itemObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    /// The parts of a notification that the engine needs, in a form that can change threads.
    private struct Note: Sendable {
        let object: ObjectIdentifier?
        let interruption: AVAudioSession.InterruptionType?
        let shouldResume: Bool
        let routeChange: AVAudioSession.RouteChangeReason?

        init(_ notification: Notification) {
            func value(_ key: String) -> UInt? { notification.userInfo?[key] as? UInt }
            object = notification.object.map { ObjectIdentifier($0 as AnyObject) }
            interruption = value(AVAudioSessionInterruptionTypeKey).flatMap(AVAudioSession.InterruptionType.init)
            shouldResume = AVAudioSession.InterruptionOptions(
                rawValue: value(AVAudioSessionInterruptionOptionKey) ?? 0
            ).contains(.shouldResume)
            routeChange = value(AVAudioSessionRouteChangeReasonKey).flatMap(AVAudioSession.RouteChangeReason.init)
        }
    }

    private func observe(
        _ name: Notification.Name, handler: @escaping @MainActor @Sendable (AVPlayerEngine, Note) -> Void
    ) {
        notifications.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] notification in
            let note = Note(notification)
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self, note)
            }
        })
    }
}
#endif
