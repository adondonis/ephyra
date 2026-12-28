import Foundation

/// Asks the server and online services for a song's lyrics, all at once, and picks the richest.
@MainActor
public final class LyricsFinder {
    private let repository: any MusicRepository
    private let services: [LyricsService]
    private let fetch: LyricsService.Fetch
    /// How long to wait for richer lyrics before showing any.
    private let patience: Duration

    private var found: [ItemID: Lyrics?] = [:]
    /// Services that asked for fewer requests, and until when.
    private var paused: [LyricsSource: Date] = [:]

    /// - Parameter isOnline: Whether to look further than the server. That sends the title, artist, album and length
    ///   of a song to the services, and nothing else.
    public convenience init(repository: any MusicRepository, isOnline: Bool) {
        self.init(
            repository: repository, services: isOnline ? LyricsService.all : [], fetch: LyricsService.web,
            patience: .seconds(2)
        )
    }

    init(
        repository: any MusicRepository, services: [LyricsService], fetch: @escaping LyricsService.Fetch,
        patience: Duration
    ) {
        self.repository = repository
        self.services = services
        self.fetch = fetch
        self.patience = patience
    }

    /// The best lyrics so far, again whenever better ones turn up. Ends without any if there are none, and fails if
    /// there are none and the server could not be asked.
    public func lyrics(for track: Track) -> AsyncThrowingStream<Lyrics, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await search(track) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private enum Event: Sendable {
        case answer(LyricsSource, Result<[LyricLine], any Error>)
        case patienceEnded
    }

    private func search(_ track: Track, show: (Lyrics) -> Void) async throws {
        if let known = found[track.id] {
            if let known { show(known) }
            return
        }
        var pending: Set<LyricsSource> = [.jellyfin]
        var best: Lyrics?
        var shown: Lyrics?
        var isPatient = true
        var failures: [LyricsSource: any Error] = [:]

        await withTaskGroup(of: Event.self) { group in
            let repository = repository, fetch = fetch, patience = patience
            group.addTask {
                do { return .answer(.jellyfin, .success(try await repository.lyrics(for: track.id))) }
                catch { return .answer(.jellyfin, .failure(error)) }
            }
            if let song = Song(track) {
                for service in services where paused[service.source].map({ $0 < .now }) ?? true {
                    pending.insert(service.source)
                    group.addTask {
                        do { return .answer(service.source, .success(try await service.lyrics(song, fetch))) }
                        catch { return .answer(service.source, .failure(error)) }
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: patience)
                return .patienceEnded
            }

            for await event in group {
                guard !Task.isCancelled else { break }
                switch event {
                case .patienceEnded: isPatient = false
                case .answer(let source, .failure(let error)):
                    pending.remove(source)
                    failures[source] = error
                    if let busy = error as? LyricsService.Busy { paused[source] = .now + busy.wait }
                case .answer(let source, .success(let lines)):
                    pending.remove(source)
                    if Self.fits(lines, track) {
                        let new = Lyrics(source: source, lines: lines)
                        if best.map({ Self.isBetter(new, than: $0) }) ?? true { best = new }
                    }
                }
                // Nothing can beat the richest there is, except the same from a source that comes first.
                let isDone = pending.isEmpty || best.map { best in
                    LyricsRichness(best.lines) == .best && !pending.contains { $0.rawValue < best.source.rawValue }
                } ?? false
                if isDone || !isPatient, let best, best != shown {
                    show(best)
                    shown = best
                }
                if isDone { break }
            }
            group.cancelAll()
        }
        try Task.checkCancellation()
        // Without an answer from everyone, there may be better ones next time.
        if failures.isEmpty { found[track.id] = .some(best) }
        if best == nil, let failure = failures[.jellyfin] { throw failure }
    }

    private static func isBetter(_ a: Lyrics, than b: Lyrics) -> Bool {
        let richness = (LyricsRichness(a.lines), LyricsRichness(b.lines))
        return richness.0 == richness.1 ? a.source.rawValue < b.source.rawValue : richness.0 > richness.1
    }

    /// Lyrics that go on after the song has ended are for another version of it.
    private static func fits(_ lines: [LyricLine], _ track: Track) -> Bool {
        guard lines.contains(where: { !$0.text.isEmpty }) else { return false }
        guard let duration = track.duration.map({ $0 / .seconds(1) }), let last = lines.compactMap(\.start).max()
        else { return true }
        return last <= duration + 2
    }
}
