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
    @State private var searchText = ""
    @State private var failure: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        @Bindable var settings = settings
        let request = Request(order: settings.playlistOrder, revision: revision + edited.revision)
        Group {
            if let playlists {
                list(of: playlists)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .libraryTitle(Text("Playlists"))
        .librarySearch(text: $searchText, prompt: "Search Playlists")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("New Playlist", systemImage: "plus") {
                    name = ""
                    isNaming = true
                }
                Menu("Sort", systemImage: "line.3.horizontal.decrease") {
                    Picker("Sort By", selection: $settings.playlistOrder) {
                        ForEach(PlaylistOrder.allCases, id: \.self) { Text($0.title) }
                    }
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

    private func list(of playlists: Pager<Playlist>) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = playlists.items.map(edited.latest)
        let found = query.isEmpty ? all : all.filter { $0.title.localizedStandardContains(query) }
        return List {
            // By position: a playlist can turn up twice if the list changes between two pages.
            ForEach(Array(found.enumerated()), id: \.offset) { _, playlist in
                PlaylistRow(playlist: playlist)
                    .listRowInsets(EdgeInsets(
                        top: 8, leading: LibraryMetrics.margin, bottom: 8, trailing: LibraryMetrics.margin
                    ))
            }
            PagerFooter(pager: playlists)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if playlists.isEmpty {
                ContentUnavailableView("No Playlists", systemImage: "music.note.list")
            } else if found.isEmpty, playlists.nextOffset == nil {
                ContentUnavailableView.search(text: query)
            }
        }
        // A search covers the playlists further down too.
        .task(id: SearchID(isSearching: !query.isEmpty, list: ObjectIdentifier(playlists))) {
            if !query.isEmpty { await playlists.loadAll() }
        }
    }

    private struct SearchID: Equatable {
        let isSearching: Bool
        let list: ObjectIdentifier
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

/// A playlist with a large cover, and a star in the margin for the favorite songs.
private struct PlaylistRow: View {
    let playlist: Playlist

    var body: some View {
        let item = SearchItem.playlist(playlist)
        NavigationLink(value: HomeItem.playlist(playlist)) {
            HStack(spacing: 12) {
                ArtworkView(artwork: playlist.artwork, pixels: 200, cornerRadius: 6, isFavorites: playlist.isFavorites)
                    .frame(width: 64)
                    .overlay(alignment: .leading) {
                        if playlist.isFavorites {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.yellow)
                                .frame(width: 17)
                                .offset(x: -17)
                                .accessibilityHidden(true)
                        }
                    }
                Text(playlist.title)
                    .lineLimit(2)
            }
        }
        .contextMenu {
            DownloadMenuButton(item: item)
            PinButton(item: item)
            RemoveDownloadButton(item: item)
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
struct PagedGrid<Item: Sendable, Header: View>: View {
    let pager: Pager<Item>
    let empty: LocalizedStringKey
    let item: (Item) -> HomeItem
    /// What the items are sorted by. Nil if they are not in alphabetical order.
    var key: ((Item) -> SortKey?)?
    /// Shown above the cards, if there are any.
    @ViewBuilder let header: Header

    var body: some View {
        ScrollView {
            // Lazy, or the footer would load every page at once.
            LazyVStack(spacing: 16) {
                if !pager.items.isEmpty {
                    header
                        .padding(.bottom, LibraryMetrics.belowButtons - 16)
                }
                ForEach(LetterIndex.groups(of: pager.items) { key?($0) }, id: \.rowID) { group in
                    VStack(alignment: .leading, spacing: LibraryMetrics.belowHeading) {
                        if let heading = group.heading { LetterHeading(heading) }
                        CardGrid(items: pager.items[group.range].map(item))
                    }
                    .padding(.top, group.range.lowerBound == 0 ? 0 : LibraryMetrics.aboveHeading - 16)
                }
                PagerFooter(pager: pager)
            }
            .padding(.horizontal, LibraryMetrics.margin)
            .padding(.top, LibraryMetrics.top)
            .padding(.bottom)
        }
        .scrollingMovesTabBar()
        .overlay {
            if pager.isEmpty { ContentUnavailableView(empty, systemImage: "music.note") }
        }
    }
}

extension PagedGrid where Header == EmptyView {
    init(pager: Pager<Item>, empty: LocalizedStringKey, item: @escaping (Item) -> HomeItem, key: ((Item) -> SortKey?)? = nil) {
        self.init(pager: pager, empty: empty, item: item, key: key) { EmptyView() }
    }
}

struct CardGrid: View {
    let items: [HomeItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 20) {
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
