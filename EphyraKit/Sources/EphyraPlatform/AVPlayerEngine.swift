#if os(iOS)
import AVFoundation
import EphyraCore

public final class AVPlayerEngine: AudioEngine {
    private let player = AVPlayer()

    public init() {}

    public var isPlaying: Bool {
        player.timeControlStatus != .paused
    }

    public var currentTime: TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    public func load(_ url: URL) {
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    public func play() throws {
        // The playback category, with the audio background mode, keeps sound going when locked.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        player.play()
    }

    public func pause() {
        player.pause()
    }
}
#endif
