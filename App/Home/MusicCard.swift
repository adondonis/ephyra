import EphyraCore
import SwiftUI

/// A card that opens its album or playlist.
struct MusicCardLink: View {
    let item: HomeItem
    /// Called before the page opens.
    var onOpen: ((HomeItem) -> Void)?

    @Environment(\.openPage) private var openPage

    var body: some View {
        link
            .buttonStyle(PressableStyle())
            .contextMenu {
                DownloadMenuButton(item: item.searchItem)
                PinButton(item: item.searchItem)
                RemoveDownloadButton(item: item.searchItem)
            }
    }

    @ViewBuilder private var link: some View {
        if let onOpen {
            Button {
                onOpen(item)
                openPage(item)
            } label: {
                MusicCard(item: item)
            }
        } else {
            NavigationLink(value: item) { MusicCard(item: item) }
        }
    }
}

/// Artwork with a title and one line of detail below.
struct MusicCard: View {
    let item: HomeItem

    @Environment(EditedPlaylists.self) private var edited

    var body: some View {
        let item = edited.latest(item)
        VStack(alignment: .leading, spacing: 2) {
            ArtworkView(artwork: item.artwork, isFavorites: item.id.isFavorites)
                .padding(.bottom, 6)
            Text(item.title)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    static var placeholder: some View {
        VStack(alignment: .leading, spacing: 2) {
            ArtworkView(artwork: nil)
                .padding(.bottom, 6)
            Text(verbatim: "Album title")
            Text(verbatim: "Artist")
        }
        .font(.subheadline)
        .redacted(reason: .placeholder)
    }
}

extension HomeItem {
    var subtitle: String? {
        switch self {
        case .album(let album): album.artist
        case .playlist(let playlist):
            playlist.trackCount.map(songCount)
        }
    }
}

extension Track {
    /// What the track knows about its album.
    var album: Album? {
        albumID.map {
            Album(id: $0, title: albumTitle ?? "", artist: albumArtist, isFavorite: false, artwork: artwork)
        }
    }
}
