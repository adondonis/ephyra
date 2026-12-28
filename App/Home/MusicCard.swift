import EphyraCore
import SwiftUI

/// Artwork with a title and one line of detail below.
struct MusicCard: View {
    let item: HomeItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ArtworkView(artwork: item.artwork)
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
        case .track(let track): track.artist
        case .playlist(let playlist):
            playlist.trackCount.map { String(AttributedString(localized: "^[\($0) song](inflect: true)").characters) }
        }
    }
}
