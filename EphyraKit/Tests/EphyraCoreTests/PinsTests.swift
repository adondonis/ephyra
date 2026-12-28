@testable import EphyraCore
import Foundation
import Testing

@MainActor
final class PinsTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/pins.json")

    deinit {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func album(_ name: String, title: String? = nil) -> SearchItem {
        .album(Album(id: ItemID(serverID: "s", itemID: name), title: title ?? name, isFavorite: false))
    }

    @Test func holdsSixWithoutRepeats() {
        let pins = Pins(file: file)
        for name in ["1", "1", "2", "3", "4", "5", "6", "7"] { pins.add(album(name)) }
        #expect(pins.items.map(\.title) == ["1", "2", "3", "4", "5", "6"])
        #expect(pins.isFull)
        pins.remove(album("2").id)
        pins.add(album("7"))
        #expect(pins.items.map(\.title) == ["1", "3", "4", "5", "6", "7"])
        #expect(Pins(file: file).items == pins.items)
    }

    @Test func songsArePinnedNextToAlbums() async {
        func song(_ title: String) -> SearchItem {
            .track(Track(id: ItemID(serverID: "s", itemID: "song"), title: title, isFavorite: false, playCount: 0))
        }
        let pins = Pins(file: file)
        pins.add(album("a"))
        pins.add(song("Old"))
        #expect(Pins(file: file).items == [album("a"), song("Old")])
        await pins.refresh(from: FakeRepository(items: [song("New"), album("a")]))
        #expect(pins.items == [album("a"), song("New")])
        pins.remove(song("New").id)
        #expect(pins.items == [album("a")])
    }

    /// Before songs could be pinned, the file held only albums and playlists.
    @Test func readsPinsFromEarlierVersions() throws {
        let old: [HomeItem] = [
            .album(Album(id: ItemID(serverID: "s", itemID: "a"), title: "a", isFavorite: false)),
            .playlist(.favorites(serverID: "s", trackCount: 2)),
        ]
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(old).write(to: file)
        #expect(Pins(file: file).items == old.map(\.searchItem))
    }

    @Test func refreshUpdatesAndDropsButKeepsTheOrder() async {
        let pins = Pins(file: file)
        for name in ["a", "gone", "b"] { pins.add(album(name)) }
        await pins.refresh(from: FakeRepository(items: [album("b", title: "New"), album("a")]))
        #expect(pins.items.map(\.title) == ["a", "New"])
        #expect(Pins(file: file).items == pins.items)
    }

    @Test func updatesOnlyWhatIsPinned() {
        let pins = Pins(file: file)
        for name in ["a", "b"] { pins.add(album(name)) }
        pins.update(album("a", title: "New"))
        pins.update(album("c"))
        #expect(pins.items.map(\.title) == ["New", "b"])
        #expect(Pins(file: file).items == pins.items)
    }

    @Test func failedRefreshKeepsEverything() async {
        let pins = Pins(file: file)
        pins.add(album("a"))
        await pins.refresh(from: FakeRepository(items: nil))
        #expect(pins.items == [album("a")])
    }
}
