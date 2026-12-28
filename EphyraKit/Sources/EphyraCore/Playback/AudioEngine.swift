import Foundation

public enum AudioEngineEvent {
    /// Sent about twice a second while playing.
    case time(TimeInterval)
    /// `isPlaying` may have changed, for example because of a phone call.
    case playingChanged
    case finished
    case failed(any Error)
}

/// Plays one audio URL at a time. The queue decides what comes next.
@MainActor
public protocol AudioEngine: AnyObject {
    /// Also true while waiting for the network.
    var isPlaying: Bool { get }
    /// Seconds into the audio right now. Nil while that is not known, such as during a seek.
    var exactPosition: TimeInterval? { get }
    var onEvent: ((AudioEngineEvent) -> Void)? { get set }

    /// Replaces the current audio. Continues to play if it was playing.
    func load(_ url: URL, at position: TimeInterval)
    func play() throws
    func pause()
    func seek(to position: TimeInterval)
    /// Unloads the audio.
    func stop()
}
