@testable import EphyraCore
import Testing

struct DiscTests {
    private func track(_ title: String, disc: Int?, number: Int? = nil) -> Track {
        Track(
            id: ItemID(serverID: "s", itemID: title), title: title, discNumber: disc, trackNumber: number,
            isFavorite: false, playCount: 0
        )
    }

    @Test func groupsByDiscInOrder() {
        let discs = Disc.grouping([track("a", disc: 1), track("b", disc: 1), track("c", disc: 2)])
        #expect(discs.map(\.number) == [1, 2])
        #expect(discs.map { $0.tracks.map(\.title) } == [["a", "b"], ["c"]])
    }

    @Test func tracksWithoutADiscSortIntoTheFirst() {
        let fromServer = [
            track("stray", disc: nil, number: 2), track("a", disc: 1, number: 1), track("c", disc: 1, number: 3),
            track("d", disc: 2, number: 1), track("e", disc: 2, number: 1),
        ]
        #expect(JellyfinSession.inAlbumOrder(fromServer).map(\.title) == ["a", "stray", "c", "d", "e"])
    }

    @Test func missingNumbersJoinTheFirstDisc() {
        let discs = Disc.grouping([track("a", disc: nil), track("b", disc: 1)])
        #expect(discs.map { $0.tracks.map(\.title) } == [["a", "b"]])
        #expect(Disc.grouping([]).isEmpty)
    }
}
