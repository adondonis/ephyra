import EphyraCore
import Testing

@MainActor
struct LetterIndexTests {
    private func letter(_ position: Int?) -> String? { position.map { LetterIndex.letters[$0] } }

    @Test func findsTheLetterOfAName() {
        #expect(letter(LetterIndex.position(of: .name("apple"))) == "A")
        #expect(letter(LetterIndex.position(of: .name("Élan"))) == "E")
        #expect(letter(LetterIndex.position(of: .name("(I Cannot) Go"))) == "I")
        #expect(letter(LetterIndex.position(of: .name("99 Problems"))) == "#")
        #expect(LetterIndex.position(of: .name("東京")) == nil)
        // Symbols count here, because the server puts these first.
        #expect(letter(LetterIndex.position(of: .sortName("(what) now"))) == "#")
        #expect(letter(LetterIndex.position(of: .sortName("wall"))) == "W")
    }

    @Test func groupsByLetter() {
        let names = ["Favorites", "!!!", "99 Problems", "apple", "Alpha", "Élan", "東京"]
        let groups = LetterIndex.groups(of: names) { $0 == "Favorites" ? nil : .name($0) }
        #expect(groups.map(\.heading) == [nil, "#", "A", "E", "東"])
        #expect(groups.map(\.range) == [0..<1, 1..<3, 3..<5, 5..<6, 6..<7])
        #expect(LetterIndex.groups(of: names) { _ in nil }.map(\.range) == [0..<7])
        #expect(LetterIndex.groups(of: [String]()) { .name($0) }.isEmpty)
    }

    private func pager(_ names: [String], failingAt failing: Int? = nil) -> Pager<String> {
        struct Failure: Error {}
        return Pager { offset in
            if offset == failing { throw Failure() }
            let end = min(offset + 2, names.count)
            return Page(items: Array(names[offset..<end]), nextOffset: end < names.count ? end : nil)
        }
    }

    private func index(of letter: String, in pager: Pager<String>) async -> Int? {
        await pager.index(ofLetter: LetterIndex.letters.firstIndex(of: letter)!, by: SortKey.name)
    }

    @Test func loadsUpToTheLetter() async {
        let pager = pager(["1", "Alpha", "東京", "Beta", "Delta", "Echo", "Foxtrot"])
        #expect(await index(of: "B", in: pager) == 3)
        #expect(pager.items.count == 4)
        #expect(await index(of: "C", in: pager) == 4) // The next letter that there is.
        #expect(await index(of: "#", in: pager) == 0)
        #expect(await index(of: "Z", in: pager) == 6)
    }

    @Test func givesUpWithoutItems() async {
        #expect(await index(of: "B", in: pager(["Alpha", "Alpha", "Beta"], failingAt: 2)) == nil)
        #expect(await index(of: "B", in: Pager { _ in Page(items: [], nextOffset: nil) }) == nil)
    }
}
