@testable import EphyraCore
import Foundation
import Testing

@MainActor
final class RecentSearchesTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/searches.json")

    deinit {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func id(_ name: String) -> ItemID { ItemID(serverID: "s", itemID: name) }
    private func artist(_ name: String, called title: String? = nil) -> SearchItem {
        .artist(Artist(id: id(name), name: title ?? name))
    }

    @Test func keepsTheNewestFirstWithoutRepeats() {
        let searches = RecentSearches(file: file)
        for item in [artist("a"), artist("b"), artist("a", called: "New Name")] { searches.add(item) }
        #expect(searches.items == [artist("a", called: "New Name"), artist("b")])
        for number in 1...20 { searches.add(artist("\(number)")) }
        #expect(searches.items.count == RecentSearches.limit)
        #expect(searches.items.first == artist("20"))
    }

    @Test func everyKindSurvivesARestartUntilCleared() {
        let searches = RecentSearches(file: file)
        searches.add(artist("artist"))
        searches.add(.album(Album(id: id("album"), title: "Album", isFavorite: false)))
        searches.add(.track(Track(id: id("track"), title: "Song", isFavorite: false, playCount: 0)))
        searches.add(.playlist(Playlist(id: id("playlist"), title: "Playlist")))
        #expect(searches.items.count == 4)
        #expect(RecentSearches(file: file).items == searches.items)
        searches.clear()
        #expect(searches.items.isEmpty)
        #expect(RecentSearches(file: file).items.isEmpty)
    }

    /// Earlier versions kept the texts.
    @Test func ignoresAnOlderFile() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"["bully"]"#.utf8).write(to: file)
        #expect(RecentSearches(file: file).items.isEmpty)
    }
}
