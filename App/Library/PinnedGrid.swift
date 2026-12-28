import EphyraCore
import SwiftUI

/// The pinned albums, playlists and songs, centered: two rows of three, or a single row where there is room.
struct PinnedGrid: View {
    let items: [SearchItem]

    @Environment(Player.self) private var player
    @Environment(\.openPage) private var openPage
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        CenteredRows(columns: sizeClass == .regular ? Pins.limit : 3, spacing: 10, rowSpacing: 16) {
            ForEach(items) { item in
                Button { open(item) } label: {
                    VStack(spacing: 6) {
                        ArtworkView(artwork: item.artwork, isFavorites: item.id.isFavorites)
                        Text(item.title)
                            .font(.footnote)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(PressableStyle())
                .contextMenu {
                    DownloadMenuButton(item: item)
                    PinButton(item: item)
                    RemoveDownloadButton(item: item)
                }
                .accessibilityHint(item.page == nil ? "Plays the song" : "")
            }
        }
    }

    private func open(_ item: SearchItem) {
        if case .track(let track) = item { player.play([track], from: String(localized: "Library")) }
        if let page = item.page { openPage(page) }
    }
}

/// Rows of equally wide views. A row that is not full is centered.
private struct CenteredRows: Layout {
    let columns: Int
    let spacing: CGFloat
    let rowSpacing: CGFloat

    private func itemWidth(in width: CGFloat) -> CGFloat {
        max((width - spacing * CGFloat(columns - 1)) / CGFloat(columns), 0)
    }

    private func rows(_ subviews: Subviews) -> [Subviews.SubSequence] {
        stride(from: 0, to: subviews.count, by: columns).map { subviews[$0..<min($0 + columns, subviews.count)] }
    }

    private func height(of row: Subviews.SubSequence, itemWidth: CGFloat) -> CGFloat {
        row.map { $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rows(subviews).map { height(of: $0, itemWidth: itemWidth(in: width)) }
        return CGSize(width: width, height: heights.reduce(0, +) + rowSpacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let itemWidth = itemWidth(in: bounds.width)
        var y = bounds.minY
        for row in rows(subviews) {
            let rowWidth = itemWidth * CGFloat(row.count) + spacing * CGFloat(row.count - 1)
            var x = bounds.midX - rowWidth / 2
            for subview in row {
                subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: itemWidth, height: nil))
                x += itemWidth + spacing
            }
            y += height(of: row, itemWidth: itemWidth) + rowSpacing
        }
    }
}

/// For menus.
struct PinButton: View {
    let item: SearchItem

    @Environment(Pins.self) private var pins

    /// They say what is pinned, because the menu of a song is often on the page of an album or playlist.
    private var titles: (pin: LocalizedStringKey, unpin: LocalizedStringKey) {
        switch item {
        case .album: ("Pin Album", "Unpin Album")
        case .playlist: ("Pin Playlist", "Unpin Playlist")
        case .track: ("Pin Song", "Unpin Song")
        case .artist: ("Pin Artist", "Unpin Artist")
        }
    }

    var body: some View {
        if pins.contains(item.id) {
            Button(titles.unpin, systemImage: "pin.slash") {
                withAnimation(Motion.tap) { pins.remove(item.id) }
            }
        } else {
            Button {
                withAnimation(Motion.tap) { pins.add(item) }
            } label: {
                Text(titles.pin)
                // A second text is shown smaller, below the first.
                if pins.isFull { Text("All \(Pins.limit) places are taken") }
                Image(systemName: "pin")
            }
            .disabled(pins.isFull)
        }
    }
}
