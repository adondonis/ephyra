import EphyraCore
import SwiftUI

/// A track on an album or playlist page: a star in the margin if it is a favorite, and a menu.
struct DetailTrackRow<Leading: View>: View {
    let tracks: Pager<Track>
    let index: Int
    /// The name of the album or playlist.
    let source: String
    /// If the page shows a playlist.
    var playlist: Playlist?
    let artist: String?
    /// Of the number or artwork, so that the separators can start at the title.
    let leadingWidth: CGFloat
    let style: TrackRowStyle
    @ViewBuilder let leading: Leading

    @Environment(Favorites.self) private var favorites
    @ScaledMetric(relativeTo: .callout) private var lineHeight: CGFloat = 19

    var body: some View {
        let track = tracks.items[index]
        let isFavorite = favorites.contains(track)
        let titleStart = leadingWidth + style.spacing
        // On album pages, the star and menu are in line with the title, not the middle of the row.
        let isAlbum = style == .album
        let sideHeight = isAlbum ? style.padding.top * 2 + lineHeight : 44
        HStack(alignment: isAlbum ? .top : .center, spacing: 0) {
            PlayableTrackRow(
                tracks: tracks, index: index, source: source, artist: artist, playlist: playlist, style: style
            ) {
                leading.frame(minWidth: leadingWidth)
            }
            MoreMenu(
                width: 44, height: style.minHeight ?? sideHeight,
                // To the edge of the screen, and a little over the end of the title.
                reach: EdgeInsets(top: 0, leading: 8, bottom: isAlbum ? 12 : 0, trailing: 12)
            ) {
                TrackMenu(track: track, isFavorite: isFavorite) { favorites.set(!isFavorite, for: track.id) }
                Section { QueueButtons(tracks: [track]) }
                    .labelStyle(.titleAndIcon)
                RemoveDownloadButton(item: .track(track))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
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
        .swipesToQueue(track)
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

/// The menu of a song.
struct TrackMenu: View {
    let track: Track
    let isFavorite: Bool
    let toggleFavorite: () -> Void

    @Environment(Player.self) private var player
    @Environment(\.addToPlaylist) private var addToPlaylist

    var body: some View {
        Group {
            MenuControls(
                item: .track(track), artist: track.artist, isFavorite: isFavorite, toggleFavorite: toggleFavorite
            )
            Section {
                PinButton(item: .track(track))
                Button("Add to Playlist", systemImage: "text.badge.plus") { addToPlaylist(track.id) }
            }
            Section {
                Button("Create Station", systemImage: "dot.radiowaves.left.and.right") {
                    player.startStation(from: track)
                }
            }
        }
        // The buttons that open the menu show only an icon.
        .labelStyle(.titleAndIcon)
    }
}

/// The buttons side by side at the top of the menu of a song or album.
struct MenuControls: View {
    let item: SearchItem
    let artist: String?
    let isFavorite: Bool
    let toggleFavorite: () -> Void

    var body: some View {
        ControlGroup {
            DownloadMenuButton(item: item)
            Button(
                isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "star.fill" : "star",
                action: toggleFavorite
            )
            // Only words, because a link to the user's server would be of no use to anyone else.
            ShareLink(item: [item.title, artist].compactMap(\.self).joined(separator: " – ")) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}

enum DetailMetrics {
    static let margin: CGFloat = 20
}
