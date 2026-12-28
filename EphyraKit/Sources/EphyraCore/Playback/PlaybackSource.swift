import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum PlaybackEvent: Sendable {
    case started
    /// Paused, resumed, or moved to another position.
    case progress
    /// Enough was heard to count as a listen. The track may still be playing.
    case played
    /// Playback is over. Does not count as a listen.
    case ended
}

public struct PlaybackReport: Sendable {
    public var event: PlaybackEvent
    public var track: ItemID
    /// The same for all reports about one play of a track.
    public var sessionID: String
    public var position: TimeInterval
    public var isPaused: Bool
}

public protocol PlaybackSource: Sendable {
    /// May contain the access token: never log or save it.
    func streamURL(for track: ItemID, quality: StreamingQuality) -> URL
    /// For the whole song in one file that iOS can play. Contains the access token: never log or save it.
    func downloadRequest(for track: ItemID, quality: StreamingQuality) -> URLRequest
    /// Music that goes well after a track. May include the track itself.
    func similarTracks(to track: ItemID, limit: Int) async throws -> [Track]
    /// The server builds play counts and history from these.
    func report(_ report: PlaybackReport) async throws
}
