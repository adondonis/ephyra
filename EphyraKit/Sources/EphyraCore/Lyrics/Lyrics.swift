import Foundation

/// The lyrics of one song, from one source.
public struct Lyrics: Hashable, Sendable {
    public var source: LyricsSource
    public var lines: [LyricLine]

    public init(source: LyricsSource, lines: [LyricLine]) {
        self.source = source
        self.lines = lines.withPauses()
    }

    public var isTimed: Bool { lines.contains { $0.start != nil } }
    /// Whether lines are on both sides, for different singers.
    public var hasSides: Bool { lines.contains(where: \.isTrailing) }

    /// The line that started last.
    public func currentLine(at time: Double) -> Int? {
        lines.lastIndex { $0.start.map { $0 <= time } ?? false }
    }

    /// Every line that is being sung, which can be more than one when singers overlap. Between two lines, the last
    /// one stays.
    public func activeLines(at time: Double) -> Set<Int> {
        guard let current = currentLine(at: time) else { return [] }
        var active: Set = [current]
        for index in lines.indices.prefix(current) {
            if let start = lines[index].start, let end = lines[index].end, start <= time, time < end {
                active.insert(index)
            }
        }
        return active
    }
}

/// Where lyrics come from. If two have equally rich lyrics, the first one here is used.
public enum LyricsSource: Int, CaseIterable, Sendable {
    case jellyfin, betterLyrics, lrcRed, lrclib, netEase

    /// All but the user's own server.
    public static let online = allCases.filter { $0 != .jellyfin }

    public var name: String {
        switch self {
        case .jellyfin: "Jellyfin"
        case .betterLyrics: "Better Lyrics"
        case .lrcRed: "lrc.red"
        case .lrclib: "LRCLIB"
        case .netEase: "NetEase Cloud Music"
        }
    }

    /// For the credit below the lyrics, which lrc.red asks for. Nil for the user's own server.
    public var website: URL? {
        switch self {
        case .jellyfin: nil
        case .betterLyrics: URL(string: "https://betterlyrics.org")
        case .lrcRed: URL(string: "https://lrc.red")
        case .lrclib: URL(string: "https://lrclib.net")
        case .netEase: URL(string: "https://music.163.com")
        }
    }
}

public struct LyricLine: Hashable, Codable, Sendable {
    /// Empty during a longer silence between two lines, or before the first.
    public var text: String
    /// Seconds into the track. Nil if the lyrics have no times.
    public var start: Double?
    public var end: Double?
    /// Empty if only the line has a time. Together they make up `text`.
    public var words: [LyricWord]
    /// Sung behind the line. Empty if there is nothing.
    public var background: [LyricWord]
    /// Who sings, if the lyrics tell singers apart. Only good for comparing.
    public var singer: String?
    /// On the other side than the first singer.
    public var isTrailing: Bool

    public init(
        text: String, start: Double?, end: Double? = nil, words: [LyricWord] = [], background: [LyricWord] = [],
        singer: String? = nil, isTrailing: Bool = false
    ) {
        self.text = text
        self.start = start
        self.end = end
        self.words = words
        self.background = background
        self.singer = singer
        self.isTrailing = isTrailing
    }
}

extension LyricLine {
    public var isPause: Bool { text.isEmpty }

    /// How far a silence is, from 0 to 1.
    public func pauseProgress(at time: Double) -> Double {
        LyricWord(text: "", start: start ?? 0, end: end ?? 0).progress(at: time)
    }

    /// When the last voice stops, if the lyrics tell.
    fileprivate var sungUntil: Double? {
        ([end ?? words.last?.end] + [background.last?.end]).compactMap(\.self).max()
    }
}

/// A word or syllable, with the space after it if there is one.
public struct LyricWord: Hashable, Codable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }

    /// How much has been sung, from 0 to 1.
    public func progress(at time: Double) -> Double {
        guard end > start else { return time >= start ? 1 : 0 }
        return min(max((time - start) / (end - start), 0), 1)
    }
}

/// How much lyrics have to offer. Exact times count first, then different singers and background vocals.
struct LyricsRichness: Comparable {
    enum Timing: Int { case none, lines, words }

    let timing: Timing
    let hasSingers: Bool
    let hasBackground: Bool

    static let best = LyricsRichness(timing: .words, hasSingers: true, hasBackground: true)

    private init(timing: Timing, hasSingers: Bool, hasBackground: Bool) {
        self.timing = timing
        self.hasSingers = hasSingers
        self.hasBackground = hasBackground
    }

    init(_ lines: [LyricLine]) {
        let sung = lines.filter { !$0.text.isEmpty }
        // A few lines without words, such as a credit, do not matter.
        timing = if sung.count(where: { !$0.words.isEmpty }) * 2 > sung.count {
            .words
        } else {
            sung.contains { $0.start != nil } ? .lines : .none
        }
        hasSingers = Set(sung.compactMap(\.singer)).count > 1
        hasBackground = sung.contains { !$0.background.isEmpty }
    }

    private var rank: (Int, Int) { (timing.rawValue, (hasSingers ? 1 : 0) + (hasBackground ? 1 : 0)) }

    static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
    static func == (a: Self, b: Self) -> Bool { a.rank == b.rank }
}

extension [LyricLine] {
    /// Seconds of silence that are worth showing.
    private static var shortestPause: Double { 5 }

    /// Puts an empty line into every longer silence, and removes all others.
    func withPauses() -> [LyricLine] {
        guard contains(where: { $0.start != nil }) else { return self }
        var result: [LyricLine] = []
        var silence = 0.0
        /// Whether the end of the last line is only a guess, because not every format has it.
        var isGuess = false
        for line in self {
            guard let start = line.start else {
                if !line.isPause { result.append(line) }
                continue
            }
            if line.isPause {
                // Some formats mark the end of a line with an empty one.
                if isGuess { (silence, isGuess) = (start, false) }
                continue
            }
            // A guess needs more room for a note that is held for long.
            if start - silence >= Self.shortestPause + (isGuess ? 3 : 0) {
                result.append(LyricLine(text: "", start: silence, end: start, isTrailing: line.isTrailing))
            }
            result.append(line)
            if let end = line.sungUntil {
                isGuess = isGuess && silence > end
                silence = Swift.max(silence, end)
            } else {
                let guess = start + 2 + 0.4 * Double(line.text.split(separator: " ").count)
                isGuess = guess >= silence
                silence = Swift.max(silence, guess)
            }
        }
        return result
    }

    /// Puts lines in order and fills in missing ends: a word lasts until the next one.
    func completed() -> [LyricLine] {
        var lines = self
        if lines.contains(where: { $0.start != nil }) {
            lines = lines.enumerated()
                .sorted { ($0.element.start ?? 0, $0.offset) < ($1.element.start ?? 0, $1.offset) }
                .map(\.element)
        }
        for index in lines.indices {
            let next = index + 1 < lines.count ? lines[index + 1].start : nil
            for word in lines[index].words.indices where lines[index].words[word].end <= lines[index].words[word].start {
                let start = lines[index].words[word].start
                let following = word + 1 < lines[index].words.count
                    ? lines[index].words[word + 1].start : lines[index].end ?? next
                // Not into a pause between two lines.
                lines[index].words[word].end = Swift.max(start, Swift.min(following ?? start + 1, start + 3))
            }
        }
        // Empty lines are pauses, which mean nothing at the start.
        return Array(lines.drop { $0.text.isEmpty })
    }
}
