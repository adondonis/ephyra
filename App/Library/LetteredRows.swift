import EphyraCore
import SwiftUI

/// Identifies what a list of the library can scroll to.
enum LetterRowID: Hashable {
    /// By the position of the first item below it.
    case heading(Int)
    case item(Int)
}

extension LetterGroup {
    var rowID: LetterRowID { .heading(range.lowerBound) }
}

/// The letter above the items that begin with it.
struct LetterHeading: View {
    private let letter: String

    init(_ letter: String) { self.letter = letter }

    var body: some View {
        Text(verbatim: letter)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The rows of a `List`, with a heading above each letter.
struct LetteredRows<Item, Row: View, Header: View>: View {
    private enum Entry {
        case heading(LetterGroup)
        case item(Int)

        var id: LetterRowID {
            switch self {
            case .heading(let group): group.rowID
            case .item(let index): .item(index)
            }
        }
    }

    let items: [Item]
    /// What the items are sorted by. Nil if they are not in alphabetical order.
    let key: ((Item) -> SortKey?)?
    /// Gets the position of the item too.
    @ViewBuilder let row: (Int, Item) -> Row
    /// Shown above the rows, if there are any.
    @ViewBuilder let header: Header

    private var hasHeader: Bool { Header.self != EmptyView.self }

    private var entries: [Entry] {
        LetterIndex.groups(of: items) { key?($0) }.flatMap { group in
            let isShown = group.heading != nil || (hasHeader && group.range.lowerBound == 0)
            return (isShown ? [Entry.heading(group)] : []) + group.range.map(Entry.item)
        }
    }

    var body: some View {
        // Headings are plain rows. As headers of sections, they would stick to the top and cover the rows.
        ForEach(entries, id: \.id) { entry in
            switch entry {
            case .heading(let group): heading(of: group)
            case .item(let index):
                // By position: an item can turn up twice if the list changes between two pages.
                row(index, items[index])
                    .listRowInsets(.horizontal, LibraryMetrics.margin)
            }
        }
    }

    @ViewBuilder private func heading(of group: LetterGroup) -> some View {
        Group {
            if hasHeader, group.range.lowerBound == 0 {
                VStack(alignment: .leading, spacing: LibraryMetrics.belowButtons) {
                    header
                    if let heading = group.heading { LetterHeading(heading) }
                }
                .padding(.top, LibraryMetrics.top)
                .padding(.bottom, group.heading == nil ? LibraryMetrics.belowButtons : LibraryMetrics.belowHeading)
            } else if let heading = group.heading {
                LetterHeading(heading)
                    .padding(.top, group.range.lowerBound == 0 ? 20 : LibraryMetrics.aboveHeading)
                    .padding(.bottom, LibraryMetrics.belowHeading)
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: LibraryMetrics.margin, bottom: 0, trailing: LibraryMetrics.margin))
        .listRowSeparator(.hidden)
    }
}

extension LetteredRows where Header == EmptyView {
    init(items: [Item], key: ((Item) -> SortKey?)?, @ViewBuilder row: @escaping (Int, Item) -> Row) {
        self.init(items: items, key: key, row: row) { EmptyView() }
    }
}
