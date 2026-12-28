import EphyraCore
import SwiftUI

struct PlaylistsView: View {
    private struct Request: Equatable {
        let order: PlaylistOrder
        /// Goes up to load the list again.
        let revision: Int
    }

    let repository: any MusicRepository

    @Environment(AppSettings.self) private var settings
    @Environment(EditedPlaylists.self) private var edited
    @State private var playlists: Pager<Playlist>?
    /// What `playlists` was loaded for.
    @State private var loaded: Request?
    @State private var revision = 0
    @State private var isNaming = false
    @State private var name = ""
    @State private var failure: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        @Bindable var settings = settings
        let request = Request(order: settings.playlistOrder, revision: revision + edited.revision)
        Group {
            if let playlists {
                PagedGrid(pager: playlists, empty: "No Playlists", item: HomeItem.playlist)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Playlists")
        .toolbarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $settings.playlistOrder) {
                        ForEach(PlaylistOrder.allCases, id: \.self) { Text($0.title) }
                    }
                }
                Button("New Playlist", systemImage: "plus") {
                    name = ""
                    isNaming = true
                }
            }
        }
        .task(id: request) {
            // Coming back from a playlist starts this again.
            guard loaded != request else { return }
            // The old list stays until the new one is there.
            let latest = Pager { [repository] in
                try await repository.playlists(sortedBy: request.order, offset: $0, limit: 50)
            }
            await latest.loadMore()
            guard !Task.isCancelled else { return }
            playlists = latest
            loaded = request
        }
        .alert("New Playlist", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create", action: create)
                .disabled(trimmedName.isEmpty)
        }
        .alert(
            "Could Not Create Playlist", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }
        ) {} message: {
            Text(failure ?? "")
        }
    }

    private func create() {
        let name = trimmedName
        guard !name.isEmpty else { return }
        Task {
            do {
                try await repository.createPlaylist(named: name)
                revision += 1
            } catch {
                failure = errorMessage(for: error)
            }
        }
    }
}

private extension PlaylistOrder {
    var title: LocalizedStringKey {
        switch self {
        case .name: "Name"
        case .recentlyUpdated: "Recently Updated"
        case .recentlyCreated: "Recently Created"
        }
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
