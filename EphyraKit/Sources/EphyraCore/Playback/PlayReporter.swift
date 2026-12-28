import Foundation

/// Tells the server what is playing, and when a track counts as listened to.
///
/// The server counts a play when it starts. Plugins such as Last.fm scrobble on the stop report, so that is
/// sent as soon as enough was heard, not when the track changes.
@MainActor
final class PlayReporter {
    private enum Stage { case waiting, started, played }

    private let source: any PlaybackSource
    private let settings: AppSettings
    /// Whether reporting was on when the track began. Otherwise all of that play stays private.
    private var isPublic = true
    private var track: ItemID?
    private var duration: TimeInterval = 0
    private var sessionID = ""
    private var stage = Stage.waiting
    /// Whether enough of the track was heard for the server to know about it.
    private(set) var wasHeard = false
    /// Seconds actually heard. Skipped parts do not count.
    private var listened: TimeInterval = 0
    private var lastPosition: TimeInterval = 0
    private var lastReportedPosition: TimeInterval = 0
    /// What the server currently shows as playing. Can be the previous track.
    private var shown: (track: ItemID, sessionID: String)?

    private var pending: [PlaybackReport] = []
    private var sending: Task<Void, Never>?

    /// Keeps quick skipping from counting as plays.
    private static let startDelay: TimeInterval = 2
    private static let playedShare = 0.75
    private static let playedTime: TimeInterval = 240
    /// Larger jumps between two positions are seeks.
    private static let longestStep: TimeInterval = 5
    /// The server gives up on a player that is silent for five minutes.
    private static let longestSilence: TimeInterval = 240

    init(source: any PlaybackSource, settings: AppSettings) {
        self.source = source
        self.settings = settings
    }

    private var playedThreshold: TimeInterval {
        duration > 0 ? min(duration * Self.playedShare, Self.playedTime) : Self.playedTime
    }

    /// A new play of a track. Nothing is sent until some of it was heard.
    func begin(_ track: Track) {
        self.track = track.id
        isPublic = settings.reportsPlays
        duration = track.duration.map { $0 / .seconds(1) } ?? 0
        lastPosition = 0
        wasHeard = false
        startOver()
    }

    private func startOver() {
        sessionID = UUID().uuidString
        stage = .waiting
        listened = 0
    }

    /// Called regularly while playing.
    func advance(to position: TimeInterval) {
        let sent = hear(upTo: position)
        if sent == .played || (stage != .waiting && position - lastReportedPosition >= Self.longestSilence) {
            // Also brings the track back after the stop report.
            progress(at: position, isPaused: false)
        }
    }

    /// The track played to its end.
    func finish() {
        hear(upTo: duration)
    }

    func seek(to position: TimeInterval, isPaused: Bool) {
        progress(at: position, isPaused: isPaused)
        // Going back to the beginning is a new listen.
        if position < Self.longestStep, lastPosition >= Self.longestStep {
            if stage == .played { startOver() } else { listened = 0 }
        }
        lastPosition = position
    }

    func progress(at position: TimeInterval, isPaused: Bool) {
        guard stage != .waiting else { return }
        send(.progress, at: position, isPaused: isPaused)
    }

    /// Nothing is playing any more.
    func end() {
        guard let shown else { return }
        self.shown = nil
        enqueue(PlaybackReport(
            event: .ended, track: shown.track, sessionID: shown.sessionID, position: 0, isPaused: true
        ))
    }

    /// Returns the last report this led to.
    @discardableResult
    private func hear(upTo position: TimeInterval) -> PlaybackEvent? {
        let step = position - lastPosition
        lastPosition = position
        if step > 0, step <= Self.longestStep { listened += step }

        var sent: PlaybackEvent?
        if stage == .waiting, listened >= min(Self.startDelay, playedThreshold) {
            stage = .started
            wasHeard = true
            send(.started, at: position, isPaused: false)
            sent = .started
        }
        if stage == .started, listened >= playedThreshold {
            stage = .played
            send(.played, at: max(duration, position), isPaused: true)
            shown = nil
            sent = .played
        }
        return sent
    }

    private func send(_ event: PlaybackEvent, at position: TimeInterval, isPaused: Bool) {
        guard let track, isPublic, settings.reportsPlays else { return }
        shown = (track, sessionID)
        lastReportedPosition = position
        enqueue(PlaybackReport(
            event: event, track: track, sessionID: sessionID, position: position, isPaused: isPaused
        ))
    }

    /// Sends reports one after another, because the server depends on their order.
    private func enqueue(_ report: PlaybackReport) {
        // On a slow connection, only the latest progress matters.
        if report.event == .progress, pending.last?.event == .progress { pending.removeLast() }
        pending.append(report)
        guard sending == nil else { return }
        sending = Task {
            while !pending.isEmpty {
                // A lost report only costs some play history.
                try? await source.report(pending.removeFirst())
            }
            sending = nil
        }
    }

    /// Lets tests wait for the server to know everything.
    func finishSending() async {
        await sending?.value
    }
}
