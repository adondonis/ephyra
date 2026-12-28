@testable import EphyraCore
import Foundation
import Testing

/// All lyrics here are made up.
struct LyricFormatTests {
    @Test func readsWordsSingersAndBackground() throws {
        let lines = try #require(TTMLParser.lines(in: """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><head><metadata>\
        <ttm:agent type="person" xml:id="v1"/><ttm:agent type="person" xml:id="v2"/>\
        <ttm:agent type="group" xml:id="v1000"/></metadata></head><body><div>\
        <p begin="1.5" end="4" ttm:agent="v1"><span begin="1.5" end="2">Pa</span><span begin="2" end="2.5">per</span> \
        <span begin="2.5" end="3">boats</span> <span ttm:role="x-bg"><span begin="3" end="3.5">(tiny</span> \
        <span begin="3.5" end="4">boats)</span></span><span ttm:role="x-translation">Papierboote</span></p>\
        <p begin="0:03.5" end="00:01:05.250" ttm:agent="v2"><span begin="3.5" end="65.25">Answer &amp; go</span></p>\
        </div><div><p begin="1:10" end="1:12" ttm:agent="v1000">All of us</p></div></body></tt>
        """))
        #expect(lines.map(\.text) == ["Paper boats", "Answer & go", "All of us"])
        #expect(lines[0].words.map(\.text) == ["Pa", "per ", "boats"])
        #expect(lines[0].words.map(\.end) == [2, 2.5, 3])
        #expect(lines[0].background.map(\.text) == ["tiny ", "boats"])
        #expect(lines.map(\.isTrailing) == [false, true, false])
        #expect(lines[1].end == 65.25)
        #expect(lines[2].start == 70)
        #expect(LyricsRichness(lines) == .best)
        #expect(TTMLParser.lines(in: "not lyrics") == nil)
    }

    @Test func singersTakeTurnsOnTwoSides() throws {
        func sides(_ singers: String...) throws -> [Bool] {
            let rows = singers.enumerated().map { "<p begin='\($0.offset)' ttm:agent='\($0.element)'>Line</p>" }
            let agents = ["a", "b", "c"].map { "<ttm:agent type='person' xml:id='\($0)'/>" }
            return try #require(TTMLParser.lines(in: "<tt xmlns:ttm='m'><head>\(agents.joined())</head>\(rows.joined())</tt>"))
                .map(\.isTrailing)
        }
        #expect(try sides("a", "a", "b", "a") == [false, false, true, false])
        #expect(try sides("b", "a", "b") == [true, false, true])
        #expect(try sides("a", "b", "c", "a") == [false, true, false, true])
        #expect(try sides("b", "b") == [false, false])
    }

    @Test func readsLRC() {
        let lines = LyricFormats.lrc("[ar:Nobody]\n[00:05.00]\n[01:02.50][00:10.00]Again\n[00:20.00] <00:20.00>One <00:20.50> two <00:21.00>")
        #expect(lines.map(\.text) == ["Again", "One two", "Again"])
        #expect(lines.map(\.start) == [10, 20, 62.5])
        #expect(lines[1].words.map(\.start) == [20, 20.5])
        #expect(lines[1].words.map(\.end) == [20.5, 21])
    }

    @Test func readsNetEaseWords() {
        let lines = LyricFormats.yrc("{\"t\":0,\"c\":[]}\n[1000,900](1000,400,0)Slow (1400,500,0)tide\n")
        #expect(lines == [LyricLine(text: "Slow tide", start: 1, end: 1.9, words: [
            LyricWord(text: "Slow ", start: 1, end: 1.4), LyricWord(text: "tide", start: 1.4, end: 1.9),
        ])])
    }

    @Test func readsLyricsfile() {
        let lines = LyricFormats.lyricsfile("""
        version: '1.0'
        metadata:
          title: Nothing
        lines:
        - text: 'Don''t: go'
          start_ms: 1000
          end_ms: 2000
          words:
          - text: 'Don''t: '
            start_ms: 1000
          - text: "go"
            start_ms: 1500
        - text: Later
          start_ms: 3000
        plain: |-
          - text: no
        """)
        #expect(lines.map(\.text) == ["Don't: go", "Later"])
        #expect(lines[0].words.map(\.end) == [1.5, 2])
        #expect(lines[1].start == 3)
        #expect(lines[1].words.isEmpty)
    }

    @Test func overlappingLinesAreActiveTogether() {
        let lyrics = Lyrics(source: .jellyfin, lines: [
            LyricLine(text: "a", start: 1, end: 5), LyricLine(text: "b", start: 3, end: 4),
            LyricLine(text: "c", start: 8, end: 9),
        ])
        #expect(lyrics.activeLines(at: 0).isEmpty)
        #expect(lyrics.activeLines(at: 3.5) == [0, 1])
        #expect(lyrics.activeLines(at: 6) == [1])
        #expect(lyrics.currentLine(at: 9.5) == 2)
    }

    private func pauses(_ lines: [LyricLine]) -> [[Double?]] {
        Lyrics(source: .jellyfin, lines: lines).lines.filter(\.isPause).map { [$0.start, $0.end] }
    }

    @Test func longSilencesBecomePauses() {
        // An intro, a short break and a long one.
        let lines = [
            LyricLine(text: "a", start: 8, end: 10), LyricLine(text: "b", start: 13, end: 15),
            LyricLine(text: "c", start: 25, end: 27),
        ]
        #expect(pauses(lines) == [[0, 8], [15, 25]])
        let lyrics = Lyrics(source: .jellyfin, lines: lines)
        #expect(Lyrics(source: .jellyfin, lines: lyrics.lines) == lyrics)
        #expect(lyrics.activeLines(at: 20) == [3])
        #expect(lyrics.lines[3].pauseProgress(at: 20) == 0.5)
    }

    @Test func overlappingVoicesAreNotAPause() {
        #expect(pauses([
            LyricLine(text: "a", start: 1, end: 20), LyricLine(text: "b", start: 2, end: 3),
            LyricLine(text: "c", start: 21, end: 22),
        ]).isEmpty)
        #expect(pauses([
            LyricLine(text: "a", start: 1, end: 3, background: [LyricWord(text: "ooh", start: 3, end: 9)]),
            LyricLine(text: "b", start: 11, end: 12),
        ]).isEmpty)
    }

    @Test func pausesWithoutLineEnds() {
        // An empty line tells where the silence begins. Without one, it takes a longer gap.
        #expect(pauses(LyricFormats.lrc("[00:01.00]One two\n[00:04.00]\n[00:10.00]Three")) == [[4, 10]])
        #expect(pauses(LyricFormats.lrc("[00:01.00]One two\n[00:04.00]\n[00:07.00]Three")).isEmpty)
        #expect(pauses(LyricFormats.lrc("[00:01.00]One two\n[00:10.00]Three\n[00:40.00]Four")).count == 1)
        #expect(pauses(LyricFormats.plain("One\n\nTwo")).isEmpty)
    }

    @Test func recognizesTheSameSong() throws {
        let track = Track(
            id: ItemID(serverID: "s", itemID: "1"), title: "Séance (feat. Guest)", artist: "Tyler, The Test, Guest",
            albumArtist: "Tyler, The Test", duration: .seconds(100), isFavorite: false, playCount: 0
        )
        let song = try #require(Song(track))
        #expect(song.firstArtist == "Tyler, The Test")
        #expect(song.matches(title: "seance", artists: ["TYLER, THE TEST"], duration: 101))
        #expect(song.matches(title: "Séance - 2011 Remaster", artists: ["Other", "Guest"], duration: nil))
        #expect(!song.matches(title: "Séance (Live)", artists: ["Tyler, The Test"], duration: 100))
        #expect(!song.matches(title: "Séance", artists: ["Tyler, The Test"], duration: 110))
        #expect(!song.matches(title: "Séance", artists: ["Somebody"], duration: 100))
    }
}

@MainActor
struct LyricsFinderTests {
    private static let line = LyricLine(text: "Line", start: 1)
    private static let word = LyricLine(text: "Word", start: 1, words: [LyricWord(text: "Word", start: 1, end: 2)])
    private static let rich = [
        LyricLine(
            text: "Rich", start: 1, words: [LyricWord(text: "Rich", start: 1, end: 2)],
            background: [LyricWord(text: "ooh", start: 1, end: 2)], singer: "a"
        ),
        LyricLine(text: "Rich", start: 3, words: [LyricWord(text: "Rich", start: 3, end: 4)], singer: "b"),
    ]

    private func service(_ source: LyricsSource, _ lines: [LyricLine], after delay: Duration = .zero) -> LyricsService {
        LyricsService(source: source) { _, _ in
            try await Task.sleep(for: delay)
            return lines
        }
    }

    private func find(
        server: [LyricLine], error: (any Error)? = nil, _ services: LyricsService..., patience: Duration = .seconds(5)
    ) async throws -> [LyricsSource] {
        let repository = FakeRepository(lyrics: server, lyricsError: error)
        let finder = LyricsFinder(repository: repository, services: services, fetch: { _ in nil }, patience: patience)
        let track = Track(
            id: ItemID(serverID: "s", itemID: "1"), title: "T", artist: "A", duration: .seconds(60), isFavorite: false,
            playCount: 0
        )
        var sources: [LyricsSource] = []
        for try await lyrics in finder.lyrics(for: track) { sources.append(lyrics.source) }
        return sources
    }

    @MainActor @Test func knowsWhetherASongHasLyrics() async {
        func song(_ id: String) -> Track {
            Track(
                id: ItemID(serverID: "s", itemID: id), title: "T", artist: "A", duration: .seconds(60),
                isFavorite: false, playCount: 0
            )
        }
        func lyrics(_ lines: [LyricLine], error: (any Error)? = nil) -> SongLyrics {
            SongLyrics(finder: LyricsFinder(
                repository: FakeRepository(lyrics: lines, lyricsError: error), services: [], fetch: { _ in nil },
                patience: .seconds(5)
            ))
        }
        let missing = lyrics([])
        #expect(!missing.isMissing) // not known yet
        await missing.load(for: song("1"))
        #expect(missing.isMissing)
        missing.prepare(for: song("1"))
        #expect(missing.isMissing)
        missing.prepare(for: song("2"))
        #expect(!missing.isMissing)

        let present = lyrics([Self.line])
        await present.load(for: song("1"))
        #expect(present.lyrics != nil && !present.isMissing)
        present.prepare(for: song("2"))
        #expect(present.lyrics == nil)

        let failed = lyrics([], error: JellyfinError.unexpectedResponse)
        await failed.load(for: song("1"))
        #expect(failed.failure != nil && !failed.isMissing)
    }

    @Test func theRichestWins() async throws {
        #expect(try await find(server: [Self.line], service(.betterLyrics, Self.rich)) == [.betterLyrics])
        #expect(try await find(
            server: [Self.line], service(.lrclib, [Self.word]), service(.lrcRed, Self.rich)
        ) == [.lrcRed])
        #expect(try await find(server: [LyricLine(text: "Plain", start: nil)], service(.netEase, [Self.line])) == [.netEase])
    }

    @Test func theServerWinsATie() async throws {
        #expect(try await find(server: [Self.word], service(.betterLyrics, [Self.word])) == [.jellyfin])
        #expect(try await find(server: Self.rich, service(.betterLyrics, Self.rich)) == [.jellyfin])
        #expect(try await find(server: [], service(.lrclib, [Self.line]), service(.lrcRed, [Self.line])) == [.lrcRed])
    }

    @Test func betterLyricsReplaceTheFirst() async throws {
        let slow = service(.betterLyrics, Self.rich, after: .milliseconds(400))
        #expect(try await find(server: [Self.line], slow, patience: .milliseconds(50)) == [.jellyfin, .betterLyrics])
    }

    @Test func otherVersionsOfASongAreIgnored() async throws {
        let late = LyricLine(text: "Late", start: 90, words: [LyricWord(text: "Late", start: 90, end: 91)])
        #expect(try await find(server: [Self.line], service(.lrclib, [late])) == [.jellyfin])
    }

    @Test func failuresOnlyMatterWithoutLyrics() async throws {
        #expect(try await find(server: [], error: JellyfinError.unauthorized, service(.lrclib, [Self.line])) == [.lrclib])
        await #expect(throws: JellyfinError.self) {
            try await find(server: [], error: JellyfinError.unauthorized, service(.lrclib, []))
        }
        #expect(try await find(server: [], service(.lrclib, [])).isEmpty)
    }

    @MainActor @Test func settingsChooseTheServices() async throws {
        let settings = AppSettings()
        let repository = FakeRepository(lyrics: [Self.line])
        let services = [service(.betterLyrics, Self.rich), service(.lrclib, [Self.word])]
        func finder(_ repository: FakeRepository) -> LyricsFinder {
            LyricsFinder(
                repository: repository, services: services, fetch: { _ in nil }, patience: .seconds(5),
                settings: settings
            )
        }
        let track = Track(
            id: ItemID(serverID: "s", itemID: "1"), title: "T", artist: "A", duration: .seconds(60), isFavorite: false,
            playCount: 0
        )
        func sources(_ finder: LyricsFinder) async throws -> [LyricsSource] {
            var sources: [LyricsSource] = []
            for try await lyrics in finder.lyrics(for: track) { sources.append(lyrics.source) }
            return sources
        }
        let known = finder(repository), unknown = finder(FakeRepository())
        #expect(try await sources(known) == [.betterLyrics])
        // A change also counts for songs that were looked up before.
        settings.disabledLyricsServices = [.betterLyrics]
        #expect(try await sources(known) == [.lrclib])
        settings.prefersServerLyrics = true
        #expect(try await sources(known) == [.jellyfin])
        #expect(try await sources(unknown) == [.lrclib])
        settings.usesOnlineLyrics = false
        #expect(try await sources(known) == [.jellyfin])
        #expect(try await sources(unknown).isEmpty)
    }

    /// Asks the real services. Run with `EPHYRA_TEST_LYRICS=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EPHYRA_TEST_LYRICS"] != nil), arguments: LyricsService.all)
    func servicesStillWork(service: LyricsService) async throws {
        let track = Track(
            id: ItemID(serverID: "s", itemID: "1"), title: "Blinding Lights", artist: "The Weeknd",
            albumTitle: "After Hours", duration: .seconds(200), isFavorite: false, playCount: 0
        )
        let lines = try await service.lyrics(try #require(Song(track)), LyricsService.web)
        let richness = LyricsRichness(lines)
        print(
            "LIVE", service.source, lines.count, "lines", richness.timing,
            "singers", richness.hasSingers, "background", richness.hasBackground
        )
        #expect(richness.timing == .words)
    }

    /// A song with several singers and background vocals.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EPHYRA_TEST_LYRICS"] != nil))
    func finderStillFindsTheRichest() async throws {
        let track = Track(
            id: ItemID(serverID: "s", itemID: "1"), title: "FATHER", artist: "Kanye West, Travis Scott",
            albumTitle: "BULLY - DELUXE", albumArtist: "Kanye West", duration: .seconds(169), isFavorite: false,
            playCount: 0
        )
        let finder = LyricsFinder(repository: FakeRepository(lyrics: [Self.line]), isOnline: true, settings: AppSettings())
        var best: Lyrics?
        for try await lyrics in finder.lyrics(for: track) { best = lyrics }
        let lyrics = try #require(best)
        print("LIVE finder", lyrics.source, "sides", lyrics.hasSides)
        #expect(LyricsRichness(lyrics.lines) == .best)
        #expect(lyrics.hasSides)
    }
}
