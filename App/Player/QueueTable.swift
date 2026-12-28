import EphyraCore
import SwiftUI

/// The songs to come, with handles to drag them into another order. Scrolling up shows the ones before.
///
/// A table view, because its rows only move up and down. Those of a `List` follow the finger in every direction.
struct QueueTable: UIViewRepresentable {
    let queue: PlayQueue
    let history: [Player.Heard]

    @Environment(Player.self) private var player
    @Environment(ArtworkSource.self) private var artwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Section: Hashable, Sendable {
        enum Kind: Hashable, Sendable {
            case history
            case upNext(PlayQueue.Origin)
            /// Only a title, in place of songs to come.
            case nothingUpNext
        }

        let kind: Kind
        /// Counts the sections before it of the same kind, such as an album around the songs added to it.
        let number: Int
    }

    enum Item: Hashable, Sendable {
        case header(Section, source: String?)
        /// With the track, because another queue uses the same entry ids again.
        case song(PlayQueue.Entry.ID, ItemID)
        case heard(Player.Heard.ID)
    }

    func makeCoordinator() -> Coordinator { Coordinator(player: player, artwork: artwork) }

    func makeUIView(context: Context) -> TableView {
        let table = TableView(frame: .zero, style: .plain)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.sectionHeaderTopPadding = 0
        table.contentInsetAdjustmentBehavior = .never
        table.estimatedRowHeight = 56
        // The player is always dark.
        table.overrideUserInterfaceStyle = .dark
        // Shows the handles.
        table.isEditing = true
        table.allowsSelectionDuringEditing = true
        context.coordinator.connect(to: table)
        return table
    }

    func updateUIView(_ table: TableView, context: Context) {
        context.coordinator.show(queue, history: history, in: table, animated: table.window != nil && !reduceMotion)
    }

    /// Starts at the songs to come, with the history out of sight above them.
    final class TableView: UITableView {
        var hasHistory = false
        private var isPlaced = false

        /// Where the songs to come begin.
        private var start: CGFloat {
            hasHistory && numberOfSections > 1 ? rect(forSection: 1).minY : 0
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            makeRoom()
            guard !isPlaced, window != nil, bounds.height > 0, numberOfSections > 0 else { return }
            isPlaced = true
            contentOffset.y = start
        }

        /// Lets even a short list scroll far enough to hide the history.
        private func makeRoom() {
            let room = hasHistory ? max(bounds.height - (contentSize.height - start), 0) : 0
            if abs(contentInset.bottom - room) > 0.5 { contentInset.bottom = room }
        }

        /// Keeps everything in its place on screen while `change` adds to the history.
        func keepingPlace(_ change: () -> Void) {
            let distance = contentOffset.y - start
            change()
            guard isPlaced else { return }
            layoutIfNeeded()
            makeRoom()
            contentOffset.y = max(start + distance, 0)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITableViewDelegate {
        private let player: Player
        private let artwork: ArtworkSource
        private var source: QueueDataSource?
        private var tracks: [PlayQueue.Entry.ID: Track] = [:]
        private var heard: [Player.Heard.ID: Track] = [:]

        init(player: Player, artwork: ArtworkSource) {
            self.player = player
            self.artwork = artwork
        }

        func connect(to table: UITableView) {
            table.register(UITableViewCell.self, forCellReuseIdentifier: "row")
            let source = QueueDataSource(tableView: table) { [weak self] table, indexPath, item in
                let cell = table.dequeueReusableCell(withIdentifier: "row", for: indexPath)
                self?.fill(cell, with: item)
                return cell
            }
            source.defaultRowAnimation = .fade
            source.onMove = { [player] in player.moveUpNext(from: $0, to: $1) }
            table.dataSource = source
            table.delegate = self
            self.source = source
        }

        func show(_ queue: PlayQueue, history: [Player.Heard], in table: TableView, animated: Bool) {
            guard let source else { return }
            let upNext = queue.upNext
            tracks = Dictionary(uniqueKeysWithValues: upNext.map { ($0.id, $0.track) })
            heard = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0.track) })
            var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
            if !history.isEmpty {
                let section = Section(kind: .history, number: 0)
                snapshot.appendSections([section])
                snapshot.appendItems([.header(section, source: nil)] + history.map { .heard($0.id) })
            }
            let onlyHistory = snapshot
            for run in queue.upNextRuns {
                let section = Section(
                    kind: .upNext(run.origin),
                    number: snapshot.sectionIdentifiers.count { $0.kind == .upNext(run.origin) }
                )
                let name: String? = switch run.origin {
                case .source: queue.source
                case .next: nil
                case .similar: String(localized: "Similar Tracks")
                }
                snapshot.appendSections([section])
                snapshot.appendItems([.header(section, source: name)] + run.entries.map { .song($0.id, $0.track.id) })
            }
            if upNext.isEmpty {
                let section = Section(kind: .nothingUpNext, number: 0)
                snapshot.appendSections([section])
                snapshot.appendItems([.header(section, source: nil)])
            }
            // Also the case right after a drag, which the table has shown already.
            let shown = source.snapshot()
            guard shown.sectionIdentifiers != snapshot.sectionIdentifiers
                || shown.itemIdentifiers != snapshot.itemIdentifiers else { return }
            let old = shown.itemIdentifiers.filter { if case .heard = $0 { true } else { false } }
            if old != history.map({ .heard($0.id) }) {
                // First only the history, at once and out of sight, so that the rest can move as usual.
                var first = onlyHistory
                for section in shown.sectionIdentifiers where section.kind != .history {
                    first.appendSections([section])
                    first.appendItems(shown.itemIdentifiers(inSection: section))
                }
                table.keepingPlace {
                    source.apply(first, animatingDifferences: false)
                    table.hasHistory = !history.isEmpty
                }
            }
            source.apply(snapshot, animatingDifferences: animated)
        }

        private func fill(_ cell: UITableViewCell, with item: Item) {
            cell.selectionStyle = .none
            cell.backgroundConfiguration = .clear()
            switch item {
            case .header(let section, let source):
                cell.configurationUpdateHandler = nil
                cell.contentConfiguration = UIHostingConfiguration { [player] in
                    QueueHeader(
                        title: section.kind.title, source: source,
                        clear: section.kind == .upNext(.next) ? { player.clearQueue() } : nil
                    )
                }
                    .margins(.horizontal, 0)
                    .margins(.vertical, 4)
            case .song(let id, _): fill(cell, with: tracks[id], playing: item)
            case .heard(let id): fill(cell, with: heard[id], playing: item)
            }
        }

        private func fill(_ cell: UITableViewCell, with track: Track?, playing item: Item) {
            guard let track else { return }
            cell.configurationUpdateHandler = { [artwork, weak self] cell, state in
                cell.contentConfiguration = UIHostingConfiguration {
                    QueueRow(track: track)
                        .opacity(state.isHighlighted ? 0.5 : 1)
                        .accessibilityAction { self?.play(item) }
                        .environment(artwork)
                }
                .margins(.horizontal, 0)
                .margins(.vertical, 4)
            }
        }

        private func play(_ item: Item) {
            switch item {
            case .header: break
            case .song(let id, _): player.skip(to: id)
            case .heard(let id): player.playAgain(id)
            }
        }

        // MARK: Delegate

        func tableView(_ table: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool { indexPath.row > 0 }

        func tableView(_ table: UITableView, didSelectRowAt indexPath: IndexPath) {
            table.deselectRow(at: indexPath, animated: false)
            if let item = source?.itemIdentifier(for: indexPath) { play(item) }
        }

        // Only the handle, without a button for deleting or room for one.
        func tableView(
            _ table: UITableView, editingStyleForRowAt indexPath: IndexPath
        ) -> UITableViewCell.EditingStyle { .none }

        func tableView(_ table: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }

        /// Songs stay in their section, below its title.
        func tableView(
            _ table: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
            toProposedIndexPath proposed: IndexPath
        ) -> IndexPath {
            if proposed.section < source.section { return IndexPath(row: 1, section: source.section) }
            if proposed.section > source.section {
                return IndexPath(row: table.numberOfRows(inSection: source.section) - 1, section: source.section)
            }
            return IndexPath(row: max(proposed.row, 1), section: source.section)
        }
    }
}

private final class QueueDataSource: UITableViewDiffableDataSource<QueueTable.Section, QueueTable.Item> {
    /// Both positions count within the songs to come, as `PlayQueue.moveUpNext` expects them.
    var onMove: (_ source: Int, _ destination: Int) -> Void = { _, _ in }

    override func tableView(_ table: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }

    // The first row of a section is its title.
    override func tableView(_ table: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        indexPath.row > 0 && sectionIdentifier(for: indexPath.section)?.kind != .history
    }

    override func tableView(_ table: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        guard source != destination, source.section == destination.section,
              let moved = itemIdentifier(for: source), let target = itemIdentifier(for: destination) else { return }
        let isDown = destination.row > source.row
        var snapshot = snapshot()
        // Songs of the sections above, and the title of this one.
        let offset = snapshot.sectionIdentifiers[..<source.section].filter { $0.kind != .history }
            .reduce(-1) { $0 + snapshot.numberOfItems(inSection: $1) - 1 }
        if isDown {
            snapshot.moveItem(moved, afterItem: target)
        } else {
            snapshot.moveItem(moved, beforeItem: target)
        }
        apply(snapshot, animatingDifferences: false)
        onMove(source.row + offset, destination.row + offset + (isDown ? 1 : 0))
    }
}

private extension QueueTable.Section.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .history: "History"
        case .upNext(.next): "Queue"
        case .upNext: "Continue Playing"
        case .nothingUpNext: "Nothing Up Next"
        }
    }
}

private struct QueueHeader: View {
    let title: LocalizedStringKey
    let source: String?
    /// For the songs that the user added.
    let clear: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let clear {
                    Button("Clear", action: clear)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("Clear Queue")
                }
            }
            if let source, !source.isEmpty {
                Text("From \(source)")
                    .lineLimit(1)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

private struct QueueRow: View {
    let track: Track

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 6)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                if let artist = track.artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
