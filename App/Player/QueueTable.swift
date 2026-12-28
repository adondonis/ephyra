import EphyraCore
import SwiftUI

/// The songs to come, with handles to drag them into another order.
///
/// A table view, because its rows only move up and down. Those of a `List` follow the finger in every direction.
struct QueueTable: UIViewRepresentable {
    let queue: PlayQueue

    @Environment(Player.self) private var player
    @Environment(ArtworkSource.self) private var artwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Section: Hashable, Sendable {
        case chosen, similar
    }

    enum Item: Hashable, Sendable {
        case header(Section, source: String?)
        /// With the track, because another queue uses the same entry ids again.
        case song(PlayQueue.Entry.ID, ItemID)
    }

    func makeCoordinator() -> Coordinator { Coordinator(player: player, artwork: artwork) }

    func makeUIView(context: Context) -> UITableView {
        let table = UITableView(frame: .zero, style: .plain)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.sectionHeaderTopPadding = 0
        table.contentInsetAdjustmentBehavior = .never
        // The player is always dark.
        table.overrideUserInterfaceStyle = .dark
        // Shows the handles.
        table.isEditing = true
        table.allowsSelectionDuringEditing = true
        context.coordinator.connect(to: table)
        return table
    }

    func updateUIView(_ table: UITableView, context: Context) {
        context.coordinator.show(queue, animated: table.window != nil && !reduceMotion)
    }

    @MainActor
    final class Coordinator: NSObject, UITableViewDelegate {
        private let player: Player
        private let artwork: ArtworkSource
        private var source: QueueDataSource?
        private var tracks: [PlayQueue.Entry.ID: Track] = [:]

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

        func show(_ queue: PlayQueue, animated: Bool) {
            guard let source else { return }
            let upNext = queue.upNext
            tracks = Dictionary(uniqueKeysWithValues: upNext.map { ($0.id, $0.track) })
            var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
            for (section, name) in [(Section.chosen, queue.source), (.similar, String(localized: "Similar Tracks"))] {
                let songs = upNext.filter { $0.isAutoplay == (section == .similar) }
                guard !songs.isEmpty else { continue }
                snapshot.appendSections([section])
                snapshot.appendItems([.header(section, source: name)] + songs.map { .song($0.id, $0.track.id) })
            }
            // Also the case right after a drag, which the table has shown already.
            let shown = source.snapshot()
            guard shown.sectionIdentifiers != snapshot.sectionIdentifiers
                || shown.itemIdentifiers != snapshot.itemIdentifiers else { return }
            source.apply(snapshot, animatingDifferences: animated)
        }

        private func fill(_ cell: UITableViewCell, with item: Item) {
            cell.selectionStyle = .none
            cell.backgroundConfiguration = .clear()
            switch item {
            case .header(_, let source):
                cell.configurationUpdateHandler = nil
                cell.contentConfiguration = UIHostingConfiguration { QueueHeader(source: source) }
                    .margins(.horizontal, 0)
                    .margins(.vertical, 4)
            case .song(let id, _):
                guard let track = tracks[id] else { return }
                cell.configurationUpdateHandler = { [artwork, player] cell, state in
                    cell.contentConfiguration = UIHostingConfiguration {
                        QueueRow(track: track)
                            .opacity(state.isHighlighted ? 0.5 : 1)
                            .accessibilityAction { player.skip(to: id) }
                            .environment(artwork)
                    }
                    .margins(.horizontal, 0)
                    .margins(.vertical, 4)
                }
            }
        }

        // MARK: Delegate

        func tableView(_ table: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool { indexPath.row > 0 }

        func tableView(_ table: UITableView, didSelectRowAt indexPath: IndexPath) {
            table.deselectRow(at: indexPath, animated: false)
            if case .song(let id, _) = source?.itemIdentifier(for: indexPath) { player.skip(to: id) }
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
    override func tableView(_ table: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { indexPath.row > 0 }

    override func tableView(_ table: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        guard source != destination, source.section == destination.section,
              let moved = itemIdentifier(for: source), let target = itemIdentifier(for: destination) else { return }
        let isDown = destination.row > source.row
        var snapshot = snapshot()
        // Songs of the sections above, and the title of this one.
        let offset = snapshot.sectionIdentifiers[..<source.section]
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

private struct QueueHeader: View {
    let source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Continue Playing")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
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
