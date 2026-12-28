import EphyraCore
import SwiftUI

/// A track on an album or playlist page: a star in the margin if it is a favorite, and a menu.
struct DetailTrackRow<Leading: View>: View {
    let tracks: Pager<Track>
    let index: Int
    /// The name of the album or playlist.
    let source: String
    let artist: String?
    /// Of the number or artwork, so that the separators can start at the title.
    let leadingWidth: CGFloat
    let style: TrackRowStyle
    @ViewBuilder let leading: Leading

    @Environment(Favorites.self) private var favorites
    @Environment(\.openPage) private var openPage
    @ScaledMetric(relativeTo: .callout) private var lineHeight: CGFloat = 19

    var body: some View {
        let track = tracks.items[index]
        let isFavorite = favorites.contains(track)
        let titleStart = leadingWidth + style.spacing
        // On album pages, the star and menu are in line with the title, not the middle of the row.
        let isAlbum = style == .album
        let sideHeight = isAlbum ? style.padding.top * 2 + lineHeight : 44
        HStack(alignment: isAlbum ? .top : .center, spacing: 0) {
            PlayableTrackRow(tracks: tracks, index: index, source: source, artist: artist, style: style) {
                leading.frame(minWidth: leadingWidth)
            }
            Menu("More", systemImage: "ellipsis") {
                FavoriteButton(isFavorite: isFavorite) { favorites.set(!isFavorite, for: track.id) }
                if !isAlbum, let album = track.album {
                    Button("Go to Album", systemImage: "square.stack") { openPage(HomeItem.album(album)) }
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: sideHeight)
            .contentShape(.rect)
        }
        .overlay(alignment: isAlbum ? .topLeading : .leading) {
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .frame(width: 17, height: sideHeight)
                    .offset(x: -17)
                    .accessibilityLabel("Favorite")
            }
        }
        .animation(Motion.detail, value: isFavorite)
        // The menu's touch area reaches into the margin.
        .listRowInsets(EdgeInsets(top: 0, leading: DetailMetrics.margin, bottom: 0, trailing: 12))
        .alignmentGuide(.listRowSeparatorLeading) { _ in titleStart }
        .alignmentGuide(.listRowSeparatorTrailing) { $0.width - (DetailMetrics.margin - 12) }
    }
}

/// For menus.
struct FavoriteButton: View {
    let isFavorite: Bool
    let action: () -> Void

    var body: some View {
        if isFavorite {
            Button("Remove from Favorites", systemImage: "star.slash", action: action)
        } else {
            Button("Add to Favorites", systemImage: "star", action: action)
        }
    }
}

enum DetailMetrics {
    static let margin: CGFloat = 20
}
