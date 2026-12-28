import Foundation
import Synchronization

/// Which libraries a session lists music from. Shared by all copies of the session.
final class LibraryFilter: Sendable {
    /// Names one page of a merged list.
    struct PageKey: Hashable {
        let path: String
        let query: [String: String]
        let offset: Int
    }

    /// Where a page of a merged list starts in the list of each library.
    struct Cursor {
        var starts: [Int]
        /// The items of the page before, to recognize what several libraries have in common.
        var previous: Set<String> = []
    }

    private struct State {
        var shown: [String]?
        var cursors: [PageKey: Cursor] = [:]
    }

    private let state = Mutex(State())

    /// Nil shows all.
    var shown: [String]? {
        get { state.withLock { $0.shown } }
        set { state.withLock { $0 = State(shown: newValue) } }
    }

    func cursor(for page: PageKey, in libraries: [String]) -> Cursor? {
        state.withLock { $0.shown == libraries ? $0.cursors[page] : nil }
    }

    func save(_ cursor: Cursor, for page: PageKey, in libraries: [String]) {
        state.withLock { if $0.shown == libraries { $0.cursors[page] = cursor } }
    }
}

/// Puts the sorted lists of several libraries together, because the server can only list one library or all.
struct LibraryMerge {
    /// One page of a library's list.
    struct Part {
        let items: [ItemResponse]
        /// Where the page starts in the whole list, and how long that is.
        let start: Int
        let total: Int

        func isEnd(_ used: Int) -> Bool { items.isEmpty || start + used >= total }
    }

    let items: [ItemResponse]
    /// Where the next page starts, or nil on the last page.
    let next: LibraryFilter.Cursor?

    /// - Parameter query: The one that all lists come from. Tells how they are sorted.
    init(_ parts: [Part], query: [String: String], cursor: LibraryFilter.Cursor, limit: Int?) {
        let order = SortOrder(query)
        var used = parts.map { _ in 0 }
        var ids: Set<String> = []
        var items: [ItemResponse] = []

        merging: while items.count < limit ?? .max {
            var best: (part: Int, keys: [SortOrder.Key])?
            for (index, part) in parts.enumerated() {
                // An artist or genre can be in several libraries.
                while used[index] < part.items.count, case let id = part.items[used[index]].mergeID,
                      ids.contains(id) || cursor.previous.contains(id) {
                    used[index] += 1
                }
                guard used[index] < part.items.count else {
                    if part.isEnd(used[index]) { continue }
                    // What comes next in this library is not known yet, and might belong here.
                    break merging
                }
                let keys = order.keys(of: part.items[used[index]], at: used[index], of: part.total)
                if best.map({ order.isBefore(keys, $0.keys) }) ?? true { best = (index, keys) }
            }
            guard let best else { break }
            let item = parts[best.part].items[used[best.part]]
            used[best.part] += 1
            ids.insert(item.mergeID)
            items.append(item)
        }

        self.items = items
        let hasMore = zip(parts, used).contains { !$0.isEnd($1) }
        next = hasMore && !items.isEmpty
            ? LibraryFilter.Cursor(starts: zip(parts, used).map { $0.start + $1 }, previous: ids) : nil
    }
}

private extension ItemResponse {
    /// The same in every library. An artist has an ID for each library they are in, and the server goes by the name.
    var mergeID: String { type == "MusicArtist" ? "artist \((name ?? "").lowercased())" : id }
}

/// The order that a query asks the server for.
private struct SortOrder {
    /// Missing values come first, as in the server's database.
    enum Key: Comparable {
        case missing, number(Int), text(String)

        init(_ number: Int?) { self = number.map(Key.number) ?? .missing }
        /// The server ignores case too.
        init(_ text: String?) { self = text.map { .text($0.lowercased()) } ?? .missing }
    }

    private let isRandom: Bool
    private let fields: [(name: String, isDescending: Bool)]

    init(_ query: [String: String]) {
        // Search results come with the best match first, whatever the query says. Taking turns keeps those on top.
        let names = query["searchTerm"] == nil ? (query["sortBy"] ?? "").split(separator: ",").map(String.init) : []
        isRandom = names == ["Random"]
        let orders = (query["sortOrder"] ?? "").split(separator: ",")
        fields = names.enumerated().map { ($1, $0 < orders.count && orders[$0] == "Descending") }
    }

    /// - Parameter total: How many items the library has.
    func keys(of item: ItemResponse, at index: Int, of total: Int) -> [Key] {
        // Each library gets a share that fits its size.
        if isRandom { return [.number((2 * index + 1) * 1_000_000 / max(total, 1))] }
        guard !fields.isEmpty else { return [.number(index)] }
        return fields.map { field in
            switch field.name {
            case "Name": Key(item.name.map(LetterIndex.cleaned))
            case "AlbumArtist": Key(item.albumArtist.map(LetterIndex.cleaned))
            case "Album": Key(item.album)
            case "ParentIndexNumber": Key(item.parentIndexNumber)
            case "IndexNumber": Key(item.indexNumber)
            case "SortName": Key(item.sortName ?? item.name)
            case "DateCreated": Key(item.dateCreated)
            case "DatePlayed": Key(item.userData?.lastPlayedDate)
            case "PlayCount": Key(item.userData?.playCount)
            case "ProductionYear": Key(item.productionYear)
            case "PremiereDate": Key(item.premiereDate)
            default: .missing
            }
        }
    }

    func isBefore(_ a: [Key], _ b: [Key]) -> Bool {
        for (index, pair) in zip(a, b).enumerated() where pair.0 != pair.1 {
            let isDescending = fields.indices.contains(index) && fields[index].isDescending
            return isDescending ? pair.0 > pair.1 : pair.0 < pair.1
        }
        return false
    }
}
