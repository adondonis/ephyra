import EphyraCore
import SwiftUI

struct PlaylistsView: View {
    @State private var playlists: Pager<Playlist>

    init(repository: any MusicRepository) {
        _playlists = State(initialValue: Pager { try await repository.playlists(offset: $0, limit: 50) })
    }

    var body: some View {
        PagedGrid(pager: playlists, empty: "No Playlists", item: HomeItem.playlist)
            .navigationTitle("Playlists")
            .toolbarTitleDisplayMode(.large)
    }
}

/// A page of cards that loads more while scrolling.
struct PagedGrid<Item: Sendable>: View {
    let pager: Pager<Item>
    let empty: LocalizedStringKey
    let item: (Item) -> HomeItem

    var body: some View {
        ScrollView {
            // Lazy, or the footer would load every page at once.
            LazyVStack(spacing: 16) {
                CardGrid(items: pager.items.map(item))
                PagerFooter(pager: pager)
            }
            .padding()
        }
        .scrollingMovesTabBar()
        .overlay {
            if pager.isEmpty { ContentUnavailableView(empty, systemImage: "music.note") }
        }
    }
}

struct CardGrid: View {
    let items: [HomeItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)], spacing: 20) {
            // By position: an item can turn up twice if the list changes between two pages.
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                MusicCardLink(item: item)
            }
        }
    }
}

/// Loads the next page when it scrolls into view.
struct PagerFooter<Item: Sendable>: View {
    let pager: Pager<Item>

    @Environment(\.signInExpired) private var signInExpired

    var body: some View {
        if let failure = pager.failure {
            VStack {
                Text(errorMessage(for: failure) ?? "")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await pager.loadMore() } }
            }
            .frame(maxWidth: .infinity)
            .onAppear {
                if case JellyfinError.unauthorized = failure { signInExpired() }
            }
        } else if let nextOffset = pager.nextOffset {
            ProgressView()
                .frame(maxWidth: .infinity)
                .task { await pager.loadMore() }
                // A list may otherwise reuse the finished spinner without animating it.
                .id(nextOffset)
        }
    }
}

extension EnvironmentValues {
    /// Call when the server rejects the token. The account then has to sign in again.
    @Entry var signInExpired: () -> Void = {}
}
