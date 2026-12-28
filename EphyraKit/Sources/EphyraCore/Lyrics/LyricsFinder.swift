import Foundation

/// Asks the server and online services for a song's lyrics, all at once, and picks the richest. The settings can turn
/// services off, or leave them out for songs that the server has lyrics for.
@MainActor
public final class LyricsFinder {
    private let repository: any MusicRepository
    private struct Options: Equatable {
        let services: Set<LyricsSource>
        let prefersServer: Bool
    }

    private let services: [LyricsService]
    private let settings: AppSettings
    private let fetch: LyricsService.Fetch
    /// How long to wait for richer lyrics before showing any.
    private let patience: Duration

    private var found: [ItemID: Lyrics?] = [:]
    /// The options that led to `found`.
    private var options: Options?
    /// Services that asked for fewer requests, and until when.
    private var paused: [LyricsSource: Date] = [:]

    /// - Parameter isOnline: Whether to look further than the server. That sends the title, artist, album and length
    ///   of a song to the services, and nothing else.
    public convenience init(repository: any MusicRepository, isOnline: Bool, settings: AppSettings) {
        self.init(
            repository: repository, services: isOnline ? LyricsService.all : [], fetch: LyricsService.web,
            patience: .seconds(2), settings: settings
        )
    }

    init(
        repository: any MusicRepository, services: [LyricsService], fetch: @escaping LyricsService.Fetch,
        patience: Duration, settings: AppSettings = AppSettings()
    ) {
        self.repository = repository
        self.services = services
        self.fetch = fetch
        self.patience = patience
        self.settings = settings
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
        let options = Options(services: settings.lyricsServices, prefersServer: settings.prefersServerLyrics)
        if options != self.options {
            found = [:]
            self.options = options
        }
        if let known = found[track.id] {
            if let known { show(known) }
            return
        }
        let available = services.filter { service in
            options.services.contains(service.source) && paused[service.source].map { $0 < .now } ?? true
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
            func askServices() {
                guard let song = Song(track) else { return }
                for service in available {
                    pending.insert(service.source)
                    group.addTask {
                        do { return .answer(service.source, .success(try await service.lyrics(song, fetch))) }
                        catch { return .answer(service.source, .failure(error)) }
                    }
                }
            }
            if !options.prefersServer { askServices() }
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
                if options.prefersServer, case .answer(.jellyfin, _) = event, best == nil { askServices() }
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
        if failures.isEmpty, options == self.options { found[track.id] = .some(best) }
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
