@testable import EphyraCore
import Foundation
import Testing

@MainActor
struct AppSettingsTests {
    private func withDefaults(_ test: (UserDefaults) throws -> Void) throws {
        let name = "ephyra-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try test(defaults)
    }

    @Test func choicesAreSaved() throws {
        try withDefaults { defaults in
            let settings = AppSettings(defaults: defaults)
            settings.wifiQuality = .kbps320
            settings.cellularQuality = .kbps128
            settings.allowsCellular = false
            settings.downloadQuality = .kbps256
            settings.downloadsOverCellular = true
            settings.prefersDownloads = true
            settings.updatesDownloadedPlaylists = false
            settings.autoplay = true
            settings.levelsVolume = true
            settings.disabledLyricsServices = [.netEase]
            settings.prefersServerLyrics = true
            settings.blursLyrics = false
            #expect(settings.lyricsKeepScreenOn) // The default.
            settings.lyricsKeepScreenOn = false
            settings.reportsPlays = false
            settings.theme = .dark
            settings.accent = .pink
            settings.playlistOrder = .recentlyUpdated
            settings.albumOrder = .releaseDate
            settings.songOrder = .mostPlayed
            let playlist = ItemID(serverID: "s", itemID: "p"), other = ItemID(serverID: "s", itemID: "o")
            settings.setTrackOrder(.artist, of: playlist)
            settings.setTrackOrder(.title, of: other)
            settings.setTrackOrder(.playlist, of: other)
            settings.hiddenHomeSections = [.mostPlayed]

            let saved = AppSettings(defaults: defaults)
            #expect(saved.wifiQuality == .kbps320)
            #expect(saved.cellularQuality == .kbps128)
            #expect(!saved.allowsCellular)
            #expect(saved.downloadQuality == .kbps256)
            #expect(saved.downloadsOverCellular && saved.prefersDownloads && !saved.updatesDownloadedPlaylists)
            #expect(saved.autoplay)
            #expect(saved.levelsVolume)
            #expect(saved.lyricsServices == [.betterLyrics, .lrcRed, .lrclib])
            #expect(saved.prefersServerLyrics)
            #expect(!saved.blursLyrics)
            #expect(!saved.lyricsKeepScreenOn)
            #expect(!saved.reportsPlays)
            #expect(saved.theme == .dark)
            #expect(saved.accent == .pink)
            #expect(saved.playlistOrder == .recentlyUpdated)
            #expect(saved.albumOrder == .releaseDate && saved.songOrder == .mostPlayed)
            #expect(saved.trackOrder(of: playlist) == .artist && saved.trackOrder(of: other) == .playlist)
            #expect(saved.homeSections == [.recentlyPlayed, .recentlyAdded, .playlists])

            saved.usesOnlineLyrics = false
            #expect(AppSettings(defaults: defaults).lyricsServices.isEmpty)
        }
    }

    @Test func unknownChoicesFallBack() throws {
        try withDefaults { defaults in
            defaults.set(64, forKey: "settings.wifiQuality")
            defaults.set("sepia", forKey: "settings.theme")
            defaults.set(HomeSection.allCases.map(\.rawValue) + ["gone"], forKey: "settings.hiddenHomeSections")
            let settings = AppSettings(defaults: defaults)
            #expect(settings.wifiQuality == .original)
            #expect(settings.theme == .system)
            #expect(settings.homeSections == HomeSection.allCases) // Never none at all.
        }
    }
}

@MainActor
final class MusicLibrariesTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
    private let repository = FakeRepository()

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func library(_ name: String) -> MusicLibrary {
        MusicLibrary(id: ItemID(serverID: "s", itemID: name), name: name)
    }

    private func libraries() -> MusicLibraries {
        MusicLibraries(
            repository: repository, file: directory.appending(path: "libraries.json"),
            homeCache: directory.appending(path: "home.json")
        )
    }

    private var shown: [String]? { repository.shown.withLock { $0?.map(\.itemID) } }

    @Test func hidesAllButTheLast() async throws {
        repository.libraries.withLock { $0 = [library("a"), library("b"), library("c")] }
        let libraries = libraries()
        await libraries.refresh()
        #expect(shown == nil)

        let cache = directory.appending(path: "home.json")
        try Data("old".utf8).write(to: cache)
        libraries.setShown(false, for: library("b").id)
        #expect(shown == ["a", "c"])
        #expect(!FileManager.default.fileExists(atPath: cache.path))
        libraries.setShown(false, for: library("a").id)
        #expect(!libraries.canHide(library("c").id))
        libraries.setShown(false, for: library("c").id) // ignored
        #expect(shown == ["c"])

        // Pages only load again when they are told to.
        #expect(libraries.revision == 0)
        libraries.applyChanges()
        libraries.applyChanges()
        #expect(libraries.revision == 1)
    }

    @Test func remembersWhatIsHidden() async {
        repository.libraries.withLock { $0 = [library("a"), library("b")] }
        let first = libraries()
        await first.refresh()
        first.setShown(false, for: library("b").id)

        // Filters before the server was asked, and while it does not answer.
        repository.shown.withLock { $0 = nil }
        repository.libraries.withLock { $0 = nil }
        let second = libraries()
        #expect(shown == ["a"])
        await second.refresh()
        #expect(second.failure != nil)
        #expect(second.all.map(\.name) == ["a", "b"])

        // A new library shows up by itself, and one that is the last to go leaves everything on.
        repository.libraries.withLock { $0 = [library("a"), library("b"), library("new")] }
        await second.refresh()
        #expect(second.failure == nil)
        #expect(shown == ["a", "new"])
        repository.libraries.withLock { $0 = [library("b")] }
        await second.refresh()
        #expect(shown == nil)
    }
}

struct LibraryMergeTests {
    private func part(
        _ items: [(id: String, name: String)], type: String = "MusicAlbum", start: Int = 0, total: Int? = nil
    ) throws -> LibraryMerge.Part {
        let json = items.map { #"{"id": "\#($0.id)", "type": "\#(type)", "name": "\#($0.name)", "sortName": "\#($0.name)"}"# }
        let decoded = try JSONDecoder().decode([ItemResponse].self, from: Data("[\(json.joined(separator: ","))]".utf8))
        return .init(items: decoded, start: start, total: total ?? items.count)
    }

    private let start = LibraryFilter.Cursor(starts: [0, 0])

    @Test func sharedItemsAppearOnce() throws {
        let parts = [
            try part([("1", "Alpha"), ("2", "beta"), ("4", "Delta")]), try part([("2", "beta"), ("3", "Coda")]),
        ]
        let all = LibraryMerge(parts, query: ["sortBy": "SortName"], cursor: start, limit: nil)
        #expect(all.items.map(\.id) == ["1", "2", "3", "4"])
        #expect(all.next == nil)

        // Also if the other one is on the next page.
        let first = LibraryMerge(parts, query: ["sortBy": "SortName"], cursor: start, limit: 2)
        let next = try #require(first.next)
        #expect(first.items.map(\.id) == ["1", "2"])
        #expect(next.starts == [2, 0])
        let second = LibraryMerge(
            [try part([("4", "Delta")], start: 2, total: 3), parts[1]], query: ["sortBy": "SortName"], cursor: next,
            limit: 2
        )
        #expect(second.items.map(\.id) == ["3", "4"])
        #expect(second.next == nil)
    }

    @Test func artistsAreTheSameByName() throws {
        let parts = [
            try part([("1", "Alpha"), ("2", "Beta")], type: "MusicArtist"), try part([("3", "Alpha")], type: "MusicArtist"),
        ]
        let merge = LibraryMerge(parts, query: ["sortBy": "SortName"], cursor: start, limit: nil)
        #expect(merge.items.map(\.id) == ["1", "2"])
    }

    @Test func searchResultsTakeTurns() throws {
        let parts = [try part([("1", "Z"), ("2", "Y")]), try part([("3", "B"), ("4", "A")])]
        let merge = LibraryMerge(
            parts, query: ["sortBy": "SortName", "searchTerm": "x"], cursor: start, limit: 3
        )
        #expect(merge.items.map(\.id) == ["1", "3", "2"])
    }

    @Test func descendingOrderIsPerField() throws {
        let parts = [try part([("1", "C"), ("2", "A")]), try part([("3", "B")])]
        let query = ["sortBy": "PlayCount,SortName", "sortOrder": "Ascending,Descending"]
        #expect(LibraryMerge(parts, query: query, cursor: start, limit: nil).items.map(\.id) == ["1", "3", "2"])
    }
}

struct TrackOrderTests {
    private func track(_ title: String, _ artist: String?, _ album: String?, disc: Int? = nil, _ number: Int) -> Track {
        Track(
            id: ItemID(serverID: "s", itemID: title), title: title, artist: artist, albumTitle: album, discNumber: disc,
            trackNumber: number, isFavorite: false, playCount: 0
        )
    }

    @Test func sortsSongs() {
        let tracks = [
            track("Song 10", "beta", "Z", 2), track("song 2", "Alpha", "Y", disc: 2, 1), track("Extra", nil, nil, 1),
            track("Ä", "Alpha", "Y", 9), track("Song 1", "Beta", "Z", 1), track("Ä", "Alpha", "Y", 9),
        ]
        func titles(_ order: TrackOrder) -> [String] { order.sorted(tracks).map(\.title) }
        #expect(titles(.playlist) == tracks.map(\.title))
        #expect(titles(.recentlyAdded) == tracks.map(\.title).reversed())
        #expect(titles(.title) == ["Ä", "Ä", "Extra", "Song 1", "song 2", "Song 10"])
        #expect(titles(.artist) == ["Ä", "Ä", "song 2", "Song 1", "Song 10", "Extra"])
        #expect(titles(.album) == ["Ä", "Ä", "song 2", "Song 1", "Song 10", "Extra"])
    }

    @Test func loadsWholePlaylists() async throws {
        let server = FakeRepository(), id = ItemID(serverID: "s", itemID: "P")
        let tracks = (0..<450).map { track("\($0)", nil, nil, $0) }
        server.lists.withLock { $0["P"] = tracks }
        #expect(try await server.allTracks(inPlaylist: id) == tracks)
    }
}

struct StreamingQualityTests {
    @Test func convertsOnlyWhatNeedsIt() {
        func details(_ kbps: Int, file: Int? = nil, isPlayable: Bool = true) -> TrackDetails {
            TrackDetails(
                bitrate: kbps * 1000, fileBitrate: (file ?? kbps) * 1000, isPlayable: isPlayable, hasLyrics: false,
                isFavorite: false
            )
        }
        #expect(!StreamingQuality.original.converts(details(5000)))
        #expect(StreamingQuality.original.converts(details(100, isPlayable: false)))
        #expect(StreamingQuality.kbps320.converts(details(900)))
        #expect(!StreamingQuality.kbps320.converts(details(320, file: 340))) // has artwork inside
        #expect(!StreamingQuality.kbps128.converts(details(64)))
    }
}
