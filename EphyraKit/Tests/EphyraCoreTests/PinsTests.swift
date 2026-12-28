@testable import EphyraCore
import Foundation
import Testing

@MainActor
final class PinsTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/pins.json")

    deinit {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func album(_ name: String, title: String? = nil) -> HomeItem {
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

    @Test func refreshUpdatesAndDropsButKeepsTheOrder() async {
        let pins = Pins(file: file)
        for name in ["a", "gone", "b"] { pins.add(album(name)) }
        await pins.refresh(from: FakeRepository(items: [album("b", title: "New"), album("a")]))
        #expect(pins.items.map(\.title) == ["a", "New"])
        #expect(Pins(file: file).items == pins.items)
    }

    @Test func failedRefreshKeepsEverything() async {
        let pins = Pins(file: file)
        pins.add(album("a"))
        await pins.refresh(from: FakeRepository(items: nil))
        #expect(pins.items == [album("a")])
    }
}
