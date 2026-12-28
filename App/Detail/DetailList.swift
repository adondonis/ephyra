import EphyraCore
import SwiftUI

/// The layout that album and playlist pages share: artwork and title, then tracks,
/// on a background that matches the artwork.
struct DetailList<Rows: View, More: View>: View {
    let title: String
    let subtitle: String?
    /// Called for a tap on the subtitle. Without it, that is only text.
    var openSubtitle: (() -> Void)?
    let detail: String?
    var overview: String?
    let artwork: Artwork?
    /// If the page shows a playlist.
    var playlist: Playlist?
    let tracks: Pager<Track>
    @ViewBuilder let rows: Rows
    /// Shown below the tracks.
    @ViewBuilder let more: More

    @Environment(Player.self) private var player
    @Environment(ArtworkSource.self) private var artworkSource
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isHeaderHidden = false
    @State private var loadedBackground: Color?

    private var isFavorites: Bool { playlist?.isFavorites == true }

    var body: some View {
        let background = isFavorites
            ? FavoritesCover.background : loadedBackground ?? artwork.flatMap(artworkSource.cachedBackground)
        List {
            Group {
                header
                    .padding(.bottom, 8)
                    .listRowInsets(EdgeInsets(
                        top: 12, leading: DetailMetrics.margin, bottom: 12, trailing: DetailMetrics.margin
                    ))
                    .listRowSeparator(.hidden, edges: .top)
                    // The line above the tracks is as wide as the page.
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                rows
                footer
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                more
                    .listRowSeparator(.hidden)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .scrollContentBackground(.hidden)
        .detailBackground(background)
        .task(id: artwork) {
            guard let artwork else { return }
            let color = await artworkSource.background(for: artwork)
            withAnimation(Motion.tap) { loadedBackground = color }
        }
        // The header already shows the title, so the bar only repeats it once that has scrolled away.
        .navigationTitle(isHeaderHidden ? title : "")
        .navigationBarTitleDisplayMode(.inline)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 330 } action: {
            isHeaderHidden = $1
        }
    }

    private var header: some View {
        VStack(spacing: 20) {
            if sizeClass == .regular {
                HStack(spacing: 32) {
                    cover
                    VStack(spacing: 20) {
                        titles
                        playButtons
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                cover
                titles
                playButtons
            }
            if let overview {
                OverviewText(title: title, text: overview)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var playButtons: some View {
        HStack(spacing: 20) {
            Button {
                Task {
                    await tracks.loadAll()
                    player.shuffle(tracks.items, from: title, playlist: playlist)
                }
            } label: {
                CircleLabel("Shuffle", systemImage: "shuffle")
            }
            .disabled(tracks.items.isEmpty)
            Button {
                Task {
                    await tracks.loadAll()
                    player.play(tracks.items, from: title, playlist: playlist)
                }
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 160, height: 48)
                    .background(Color.primary, in: .capsule)
            }
            .disabled(tracks.items.isEmpty)
            // Holds its place until the app can download music.
            Button {} label: {
                CircleLabel("Download", systemImage: "arrow.down")
            }
            .disabled(true)
        }
        .buttonStyle(PressableStyle())
    }

    private var cover: some View {
        ArtworkView(artwork: artwork, pixels: 1000, cornerRadius: 10, isFavorites: isFavorites)
            .frame(maxWidth: 280)
            .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
    }

    private var titles: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Group {
                    if let openSubtitle {
                        Button(subtitle, action: openSubtitle)
                            .buttonStyle(PressableStyle())
                    } else {
                        Text(subtitle)
                    }
                }
                .font(.title3)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private var footer: some View {
        if tracks.nextOffset != nil {
            PagerFooter(pager: tracks)
        } else if tracks.items.isEmpty {
            Text("No Songs")
                .foregroundStyle(.secondary)
        } else {
            let length = tracks.items.compactMap(\.duration).reduce(.zero, +)
            Text("\(songCount(tracks.items.count)), \(length.formatted(.units(allowed: [.hours, .minutes], width: .wide)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

func songCount(_ count: Int) -> String {
    String(AttributedString(localized: "^[\(count) song](inflect: true)").characters)
}
