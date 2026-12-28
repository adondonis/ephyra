import EphyraCore
import SwiftUI

enum TrackRowStyle {
    /// Among other lists, with the length of the track.
    case list
    /// On its album's page, with everything in line with the title.
    case album
    /// On a playlist's page.
    case playlist

    var spacing: CGFloat { self == .album ? 9 : 12 }

    var padding: EdgeInsets {
        switch self {
        case .list: EdgeInsets()
        // The same above and below, or a row without an artist seems to have an empty line.
        case .album: EdgeInsets(top: 12.5, leading: 0, bottom: 12.5, trailing: 0)
        case .playlist: EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        }
    }

    var minHeight: CGFloat? {
        switch self {
        case .list, .album: nil
        case .playlist: 56
        }
    }
}

struct TrackRow<Leading: View>: View {
    let track: Track
    let artist: String?
    var isCurrent = false
    var isDownloaded = false
    var style = TrackRowStyle.list
    /// A track number or artwork.
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(alignment: style == .album ? .firstTextBaseline : .center, spacing: style.spacing) {
            leading
            VStack(alignment: .leading, spacing: style == .list ? 2 : 1) {
                Text(track.title)
                    .lineLimit(style == .album ? 2 : 1)
                if let artist {
                    Text(artist)
                        .font(style == .list ? .subheadline : .footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Downloaded")
            }
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.footnote)
                    .accessibilityHidden(true)
            }
            if style == .list, let duration = track.duration {
                Text(duration, format: .time(pattern: .minuteSecond))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(duration.formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
            }
        }
        .font(style == .list ? .body : .callout)
        .padding(style.padding)
        .frame(minHeight: style.minHeight)
        .accessibilityElement(children: .combine)
    }
}

/// A row that does something with its track, and shows whether it is the one playing.
struct TrackButton<Leading: View>: View {
    let track: Track
    let artist: String?
    var style = TrackRowStyle.list
    let action: () -> Void
    @ViewBuilder let leading: Leading

    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @Environment(\.highlight) private var highlight

    var body: some View {
        let isCurrent = player.current?.id == track.id
        Button(action: action) {
            TrackRow(
                track: track, artist: artist, isCurrent: isCurrent, isDownloaded: downloads.isDownloaded(track.id),
                style: style
            ) { leading }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isCurrent ? highlight : .primary)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .contextMenu {
            DownloadMenuButton(item: .track(track))
            PinButton(item: .track(track))
            Section { QueueButtons(tracks: [track]) }
            RemoveDownloadButton(item: .track(track))
        }
    }
}

/// A row that plays its list from that track on.
struct PlayableTrackRow<Leading: View>: View {
    let tracks: Pager<Track>
    let index: Int
    /// The name of the album or playlist.
    let source: String
    let artist: String?
    /// If the list is a playlist.
    var playlist: Playlist?
    /// Whether the queue gets the whole list, or only what has loaded so far.
    var loadsWholeList = true
    var style = TrackRowStyle.list
    @ViewBuilder let leading: Leading

    @Environment(Player.self) private var player

    var body: some View {
        TrackButton(track: tracks.items[index], artist: artist, style: style) {
            if loadsWholeList {
                return player.play(tracks, startingAt: index, from: source, playlist: playlist)
            }
            Task {
                // Loading only ever adds to the end, so the index stays right.
                if index + 50 > tracks.items.count { await tracks.loadMore() }
                player.play(tracks.items, startingAt: index, from: source, playlist: playlist)
            }
        } leading: {
            leading
        }
    }
}
