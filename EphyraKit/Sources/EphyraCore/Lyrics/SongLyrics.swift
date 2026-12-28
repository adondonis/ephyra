import Observation

/// The lyrics of the song on screen, as far as they are known.
@MainActor @Observable
public final class SongLyrics {
    public private(set) var lyrics: Lyrics?
    public private(set) var failure: (any Error)?
    /// Everyone was asked, and nobody has any.
    public private(set) var isMissing = false

    private let finder: LyricsFinder
    @ObservationIgnored private var track: ItemID?

    public init(finder: LyricsFinder) {
        self.finder = finder
    }

    /// Forgets the lyrics of any other song.
    public func prepare(for track: Track?) {
        guard track?.id != self.track else { return }
        self.track = track?.id
        lyrics = nil
        failure = nil
        isMissing = false
    }

    /// Does nothing if the song has its lyrics already. Otherwise it is worth asking again.
    public func load(for track: Track) async {
        prepare(for: track)
        guard lyrics == nil else { return }
        do {
            for try await found in finder.lyrics(for: track) {
                guard !Task.isCancelled, self.track == track.id else { return }
                lyrics = found
                failure = nil
                isMissing = false
            }
            guard !Task.isCancelled, self.track == track.id else { return }
            failure = nil
            isMissing = lyrics == nil
        } catch {
            guard !Task.isCancelled, self.track == track.id else { return }
            failure = error
            isMissing = false
        }
    }
}
