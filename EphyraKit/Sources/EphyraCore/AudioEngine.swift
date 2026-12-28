import Foundation

/// Plays one audio URL at a time. The queue decides what comes next.
@MainActor
public protocol AudioEngine: AnyObject {
    var isPlaying: Bool { get }
    /// Seconds into the loaded audio.
    var currentTime: TimeInterval { get }

    func load(_ url: URL)
    func play() throws
    func pause()
}
