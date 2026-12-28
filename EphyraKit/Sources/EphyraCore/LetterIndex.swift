import Foundation

/// Finds the place of a letter in a list that the server sorted by name.
public enum LetterIndex {
    /// In the order of the server, which puts digits and symbols first.
    public static let letters = ["#"] + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)

    /// Where the letter of an item is in `letters`. Nil if it is in another script.
    public static func position(of key: SortKey) -> Int? {
        guard let first = first(of: key)?.unicodeScalars.first else { return 0 }
        if ("a"..."z").contains(first) { return Int(first.value - ("a" as Unicode.Scalar).value) + 1 }
        return first.properties.isAlphabetic ? nil : 0
    }

    /// What to write above the items that begin like this one.
    static func heading(of key: SortKey) -> String {
        position(of: key).map { letters[$0] } ?? first(of: key)?.uppercased() ?? letters[0]
    }

    /// Splits a sorted list wherever the letter changes.
    /// - Parameter key: Nil for items that are not in alphabetical order. Those have no heading.
    public static func groups<Item>(of items: [Item], by key: (Item) -> SortKey?) -> [LetterGroup] {
        var groups: [LetterGroup] = []
        for (index, item) in items.enumerated() {
            let heading = key(item).map(heading)
            if let last = groups.last, last.heading == heading {
                groups[groups.count - 1].range = last.range.lowerBound..<index + 1
            } else {
                groups.append(LetterGroup(heading: heading, range: index..<index + 1))
            }
        }
        return groups
    }

    /// Only looks at the start of the name, because lists can be very long.
    private static func first(of key: SortKey) -> String? {
        let first = switch key {
        case .name(let name): name.first { $0.isLetter || $0.isNumber }
        case .sortName(let name): name.first
        }
        return first.map { folded(String($0)) }
    }

    /// What the server compares when it sorts by the name of a song or artist: no accents, and no punctuation.
    static func cleaned(_ name: String) -> String {
        folded(name).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// What the server sorts an item by.
public enum SortKey: Hashable, Sendable {
    /// The name of a song or artist, where symbols do not count.
    case name(String)
    /// The sort name of an album, artist or genre, where any symbols in front do count.
    case sortName(String)
}

/// Items that follow each other and begin with the same letter.
public struct LetterGroup: Hashable, Sendable {
    /// Nil for items without an alphabetical order.
    public let heading: String?
    /// Their positions in the list.
    public internal(set) var range: Range<Int>
}

extension Pager {
    /// The first item at a position of `LetterIndex.letters` or after it, or else the last item. Loads as many pages as
    /// that takes. Nil if a page fails, the task is cancelled or there are no items.
    public func index(ofLetter target: Int, by key: (Item) -> SortKey?) async -> Int? {
        var checked = 0
        while true {
            if let found = items[checked...].firstIndex(where: { key($0).flatMap(LetterIndex.position).map { $0 >= target } ?? false }) {
                return found
            }
            checked = items.count
            guard nextOffset != nil else { return items.indices.last }
            await loadMore()
            if failure != nil || Task.isCancelled { return nil }
        }
    }
}
