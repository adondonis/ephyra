import EphyraCore
import SwiftUI

/// A page with everything of one kind by an artist.
enum ArtistPage: Hashable {
    case songs(Artist)
    case albums(Artist)
}

/// A large photo that fades into a matching background, then the artist's latest album, songs and albums,
/// and similar artists.
struct ArtistView: View {
    /// How many albums the row shows. From this many on, its heading opens a page with all of them.
    private static let albumLimit = 12

    private let repository: any MusicRepository
    @State private var artist: Artist
    /// An artist opened from an album has only a name yet.
    @State private var hasDetails = false
    @State private var tracks: Pager<Track>
    @State private var albums: Pager<Album>
    @State private var latestSongCount: Int?
    @State private var similar: [Artist] = []
    @State private var isHeaderHidden = false
    @State private var isOverviewOpen = false
    @State private var loadedBackground: Color?

    @Environment(Player.self) private var player
    @Environment(Favorites.self) private var favorites
    @Environment(ArtworkSource.self) private var artworkSource

    init(artist: Artist, repository: any MusicRepository) {
        self.repository = repository
        _artist = State(initialValue: artist)
        _tracks = State(initialValue: Pager {
            try await repository.tracks(byArtist: artist.id, offset: $0, limit: 100)
        })
        _albums = State(initialValue: Pager {
            try await repository.albums(byArtist: artist.id, offset: $0, limit: Self.albumLimit)
        })
    }

    private var latest: Album? { albums.items.first }

    /// The latest album stands in for an artist without a photo.
    private var artwork: Artwork? { artist.artwork ?? (hasDetails ? latest?.artwork : nil) }

    var body: some View {
        let background = loadedBackground ?? artwork.flatMap(artworkSource.cachedBackground)
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header(background: background ?? Color(.systemBackground))
                if let latest { latestAlbum(latest) }
                if !tracks.isEmpty { topSongs }
                if !albums.isEmpty { allAlbums }
                if !similar.isEmpty { similarArtists }
            }
            .padding(.bottom, 24)
        }
        .scrollingMovesTabBar()
        // The photo reaches the top of the screen, with only the buttons on it.
        .ignoresSafeArea(edges: .top)
        .scrollEdgeEffectHidden(!isHeaderHidden, for: .top)
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentOffset.y > ArtistHeader.height(in: $0.containerSize.height) - 200
        } action: {
            isHeaderHidden = $1
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Shuffle", systemImage: "shuffle") { play(shuffled: true) }
                        .disabled(tracks.items.isEmpty)
                    let isFavorite = favorites.contains(artist)
                    FavoriteButton(isFavorite: isFavorite) { favorites.set(!isFavorite, for: artist.id) }
                }
            }
        }
        .detailBackground(background)
        .navigationTitle(isHeaderHidden ? artist.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: artwork) {
            guard let artwork else { return }
            let color = await artworkSource.background(for: artwork)
            withAnimation(Motion.tap) { loadedBackground = color }
        }
        .task {
            if let full = try? await repository.artist(artist.id) {
                withAnimation(Motion.tap) { artist = full }
            }
            hasDetails = true
        }
        .task(id: latest?.id) {
            guard let latest else { return }
            latestSongCount = try? await repository.tracks(inAlbum: latest.id).count
        }
        .task {
            // An extra, so the page does without it if it cannot be loaded.
            if let found = try? await repository.similarArtists(to: artist.id, limit: 20) {
                withAnimation(Motion.tap) { similar = found }
            }
        }
    }

    private func play(shuffled: Bool = false) {
        Task {
            await tracks.loadAll()
            if shuffled {
                player.shuffle(tracks.items, from: artist.name)
            } else {
                player.play(tracks.items, from: artist.name)
            }
        }
    }

    private func header(background: Color) -> some View {
        ArtistHeader(artwork: artwork, background: background) {
            VStack(spacing: 16) {
                Text(artist.name)
                    .font(.largeTitle.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 24) {
                    Button { isOverviewOpen = true } label: {
                        CircleLabel("About", systemImage: "info")
                    }
                    .disabled(artist.overview == nil)
                    Button { play() } label: {
                        Label("Play", systemImage: "play.fill")
                            .labelStyle(.iconOnly)
                            .font(.title)
                            .foregroundStyle(Color(.systemBackground))
                            .frame(width: 72, height: 72)
                            .background(Color.primary, in: .circle)
                    }
                    .disabled(tracks.items.isEmpty)
                    let isFavorite = favorites.contains(artist)
                    Button { favorites.set(!isFavorite, for: artist.id) } label: {
                        CircleLabel(
                            isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: isFavorite ? "star.fill" : "star"
                        )
                    }
                }
                .buttonStyle(PressableStyle())
            }
            .padding(.horizontal, DetailMetrics.margin)
        }
        .overviewSheet(isPresented: $isOverviewOpen, title: artist.name, text: artist.overview ?? "")
    }

    private func latestAlbum(_ album: Album) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: HomeItem.album(album)) {
                HStack(spacing: 12) {
                    ArtworkView(artwork: album.artwork, cornerRadius: 10)
                        .frame(width: 96)
                    VStack(alignment: .leading, spacing: 2) {
                        if let date = releaseDate(of: album) {
                            Text(date)
                                .foregroundStyle(.secondary)
                        }
                        Text(album.title)
                            .font(.headline)
                            .lineLimit(2)
                        if let latestSongCount {
                            Text(songCount(latestSongCount))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            // Holds its place until the app can download music.
            Button {} label: { CircleLabel("Download", systemImage: "arrow.down", size: 32) }
                .disabled(true)
        }
        .buttonStyle(PressableStyle())
        .padding(12)
        .background(Color.primary.opacity(0.1), in: .rect(cornerRadius: 22))
        .padding(.horizontal, DetailMetrics.margin)
    }

    private func releaseDate(of album: Album) -> String? {
        guard let date = album.releaseDate else { return album.year.map(String.init) }
        // A day, not a moment, so it is the same in every time zone.
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = .gmt
        return date.formatted(style)
    }

    private var topSongs: some View {
        let shown = Array(tracks.items.prefix(5).enumerated())
        return VStack(alignment: .leading, spacing: 8) {
            heading("Top Songs", page: tracks.items.count > shown.count ? .songs(artist) : nil)
            if tracks.items.isEmpty {
                PagerFooter(pager: tracks)
            } else {
                VStack(spacing: 0) {
                    ForEach(shown, id: \.offset) { index, track in
                        DetailTrackRow(
                            tracks: tracks, index: index, source: artist.name,
                            artist: track.albumTitle ?? track.artist, leadingWidth: 48, style: .playlist
                        ) {
                            ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 5)
                                .frame(width: 48)
                        }
                        // Outside of a list, the row has no margins or separators of its own.
                        .padding(.leading, DetailMetrics.margin)
                        .padding(.trailing, 12)
                        if index < shown.count - 1 {
                            Divider()
                                .padding(.leading, DetailMetrics.margin + 48 + TrackRowStyle.playlist.spacing)
                                .padding(.trailing, DetailMetrics.margin)
                        }
                    }
                }
            }
        }
    }

    private var allAlbums: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Albums", page: albums.items.count >= Self.albumLimit ? .albums(artist) : nil)
            if albums.items.isEmpty {
                PagerFooter(pager: albums)
            } else {
                CardRow(items: albums.items.map(HomeItem.album))
            }
        }
    }

    private var similarArtists: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Similar Artists", page: nil)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(similar) { artist in
                        NavigationLink(value: artist) {
                            VStack(spacing: 8) {
                                ArtworkView(artwork: artist.artwork, cornerRadius: 70)
                                Text(artist.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                            }
                            .frame(width: 140)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    /// - Parameter page: Where the heading leads, if there is more than the section shows.
    @ViewBuilder private func heading(_ title: LocalizedStringKey, page: ArtistPage?) -> some View {
        Group {
            if let page {
                NavigationLink(value: page) {
                    HStack(spacing: 4) {
                        Text(title)
                        Image(systemName: "chevron.forward")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(title)
            }
        }
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, DetailMetrics.margin)
    }
}

/// A photo as wide as the page that blurs and fades into the background, with `content` at its lower end.
private struct ArtistHeader<Content: View>: View {
    let artwork: Artwork?
    let background: Color
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .containerRelativeFrame(.vertical) { height, _ in ArtistHeader<EmptyView>.height(in: height) }
            .frame(maxWidth: .infinity)
            .overlay { photo }
            .overlay {
                photo
                    .blur(radius: 24, opaque: true)
                    .mask { fade(from: 0.5, to: 0.75, color: .black) }
            }
            .overlay { fade(from: 0.55, to: 1, color: background) }
            .clipped()
            // Pulling the page down enlarges the photo instead of leaving a gap above it.
            .visualEffect { photo, geometry in
                let pull = max(geometry.frame(in: .scrollView).minY, 0)
                return photo.scaleEffect(1 + pull / max(geometry.size.height, 1), anchor: .bottom)
            }
            .allowsHitTesting(false)
            .overlay(alignment: .bottom) { content }
    }

    private var photo: some View {
        Color.clear
            .overlay(alignment: .top) {
                ArtworkView(artwork: artwork, pixels: 1200, cornerRadius: 0)
                    .aspectRatio(1, contentMode: .fill)
            }
            .clipped()
    }

    private func fade(from start: CGFloat, to end: CGFloat, color: Color) -> some View {
        LinearGradient(
            stops: [.init(color: color.opacity(0), location: start), .init(color: color, location: end)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

extension ArtistHeader where Content == EmptyView {
    /// Tall enough for the title and buttons on an iPhone on its side.
    nonisolated static func height(in container: CGFloat) -> CGFloat { max(container * 0.58, 340) }
}
