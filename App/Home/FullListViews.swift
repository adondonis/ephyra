import EphyraCore
import SwiftUI

struct PlaylistsView: View {
    @State private var playlists: Pager<Playlist>

    init(repository: any MusicRepository) {
        _playlists = State(initialValue: Pager { try await repository.playlists(offset: $0, limit: 50) })
    }

    var body: some View {
        ScrollView {
            CardGrid(items: playlists.items.map(HomeItem.playlist))
                .padding()
            PagerFooter(pager: playlists)
        }
        .navigationTitle("Playlists")
    }
}

struct FavoritesView: View {
    @State private var albums: Pager<Album>
    @State private var tracks: Pager<Track>

    init(repository: any MusicRepository) {
        _albums = State(initialValue: Pager { try await repository.favoriteAlbums(offset: $0, limit: 50) })
        _tracks = State(initialValue: Pager { try await repository.favoriteTracks(offset: $0, limit: 50) })
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !albums.items.isEmpty {
                    header("Albums")
                    CardGrid(items: albums.items.map(HomeItem.album))
                }
                PagerFooter(pager: albums)
                // Songs come after the last album, so they wait until all albums are there.
                if albums.nextOffset == nil {
                    if !tracks.items.isEmpty {
                        header("Songs")
                        CardGrid(items: tracks.items.map(HomeItem.track))
                    }
                    PagerFooter(pager: tracks)
                }
            }
            .padding()
        }
        .navigationTitle("Favorites")
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CardGrid: View {
    let items: [HomeItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)], spacing: 20) {
            // By position: an item can turn up twice if the list changes between two pages.
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                MusicCard(item: item)
            }
        }
    }
}

/// Loads the next page when it scrolls into view.
struct PagerFooter<Item: Sendable>: View {
    let pager: Pager<Item>

    var body: some View {
        if let failure = pager.failure {
            VStack {
                Text(errorMessage(for: failure) ?? "")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await pager.loadMore() } }
            }
            .frame(maxWidth: .infinity)
        } else if let nextOffset = pager.nextOffset {
            ProgressView()
                .frame(maxWidth: .infinity)
                .task(id: nextOffset) { await pager.loadMore() }
        }
    }
}
