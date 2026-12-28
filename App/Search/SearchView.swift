import EphyraCore
import SwiftUI

struct SearchView: View {
    let repository: any MusicRepository
    let recent: RecentSearches
    @Binding var path: NavigationPath

    @Environment(Player.self) private var player
    @Environment(\.openPage) private var openPage
    @Environment(\.signInExpired) private var signInExpired
    @State private var text = ""
    /// Together with the text they are for.
    @State private var found: (text: String, results: SearchResults)?
    @State private var failure: (any Error)?
    @State private var attempt = 0

    private struct Request: Hashable {
        let text: String
        let attempt: Int
    }

    private var query: String { text.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack(path: $path) {
            // A list, because only its rows can be swiped.
            List {
                // Older results stay on screen while typing.
                if !query.isEmpty, failure == nil, let results = found?.results {
                    rows(for: results)
                } else if query.isEmpty, !recent.items.isEmpty {
                    recentRows
                }
            }
            .listStyle(.plain)
            .scrollingMovesTabBar()
            .overlay { status }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Search")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbar() }
            .searchable(
                text: $text, placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Artists, Songs, & More"
            )
            .autocorrectionDisabled()
            .musicDestinations(repository: repository)
            .task(id: Request(text: query, attempt: attempt)) { await search() }
        }
    }

    private func search() async {
        let query = query
        // Coming back from another page starts this again.
        guard !query.isEmpty, found?.text != query else {
            if query.isEmpty { found = nil }
            return failure = nil
        }
        do {
            // Waits for a pause in the typing.
            try await Task.sleep(for: .milliseconds(300))
            let results = try await repository.search(query, limit: 20)
            try Task.checkCancellation()
            found = (query, results)
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            if case JellyfinError.unauthorized = error { signInExpired() }
            failure = error
        }
    }

    @ViewBuilder private var status: some View {
        if query.isEmpty {
            if recent.items.isEmpty {
                ContentUnavailableView(
                    "No Recent Searches", systemImage: "magnifyingglass",
                    description: Text("Your recent searches will appear here")
                )
            }
        } else if let failure, let message = errorMessage(for: failure) {
            ContentUnavailableView {
                Label("Could Not Search", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") {
                    self.failure = nil
                    attempt += 1
                }
            }
        } else if let found {
            if found.results.isEmpty { ContentUnavailableView.search(text: found.text) }
        } else {
            ProgressView()
        }
    }

    @ViewBuilder private var recentRows: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Recently Searched")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Clear") {
                withAnimation(Motion.tap) { recent.clear() }
            }
            // Otherwise a tap anywhere in the row counts.
            .buttonStyle(.borderless)
            .accessibilityLabel("Clear Recent Searches")
        }
        .listRowInsets(Self.insets(top: 16, bottom: 4))
        .listRowSeparator(.hidden)
        rows(recent.items) { item in
            Button { open(item) } label: { RecentRow(item: item) }
                .buttonStyle(.plain)
                .swipesToQueue(item.track)
        }
    }

    private func open(_ item: SearchItem) {
        if case .track(let track) = item { player.play([track], from: String(localized: "Search")) }
        if let page = item.page { openPage(page) }
    }

    private func remember(_ item: HomeItem) {
        switch item {
        case .album(let album): recent.add(.album(album))
        case .playlist(let playlist): recent.add(.playlist(playlist))
        }
    }

    @ViewBuilder private func rows(for results: SearchResults) -> some View {
        if !results.artists.isEmpty {
            heading("Artists")
            rows(results.artists) { artist in
                Button {
                    recent.add(.artist(artist))
                    openPage(artist)
                } label: {
                    ArtistRow(artist: artist)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        if !results.albums.isEmpty {
            heading("Albums")
            cards(results.albums.map(HomeItem.album))
        }
        if !results.tracks.isEmpty {
            heading("Songs")
            rows(results.tracks) { track in
                TrackButton(track: track, artist: track.artist) {
                    recent.add(.track(track))
                    player.play([track], from: String(localized: "Search"))
                } leading: {
                    ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 4)
                        .frame(width: 44)
                }
                .swipesToQueue(track)
            }
        }
        if !results.playlists.isEmpty {
            heading("Playlists")
            cards(results.playlists.map(HomeItem.playlist))
        }
    }

    private static func insets(top: CGFloat, bottom: CGFloat) -> EdgeInsets {
        EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16)
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
            .listRowInsets(Self.insets(top: 20, bottom: 4))
            .listRowSeparator(.hidden)
    }

    private func cards(_ items: [HomeItem]) -> some View {
        CardRow(items: items, onOpen: remember)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowSeparator(.hidden)
    }

    private func rows<Item: Identifiable>(
        _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View
    ) -> some View {
        ForEach(items) { item in
            row(item)
                .listRowInsets(Self.insets(top: 4, bottom: 4))
                // The heading is right above the first one.
                .listRowSeparator(item.id == items.first?.id ? .hidden : .automatic, edges: .top)
        }
    }
}

private extension SearchItem {
    var track: Track? { if case .track(let track) = self { track } else { nil } }
}

/// Something found earlier, with what kind of thing it is.
private struct RecentRow: View {
    let item: SearchItem

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(
                artwork: item.artwork, pixels: 150, cornerRadius: isArtist ? 24 : 4, isFavorites: item.id.isFavorites
            )
            .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if !isTrack {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isArtist: Bool { if case .artist = item { true } else { false } }
    private var isTrack: Bool { if case .track = item { true } else { false } }

    private var detail: String {
        let (kind, artist): (String, String?) = switch item {
        case .artist: (String(localized: "Artist"), nil)
        case .album(let album): (String(localized: "Album"), album.artist)
        case .track(let track): (String(localized: "Song"), track.artist)
        case .playlist: (String(localized: "Playlist"), nil)
        }
        return [kind, artist].compactMap(\.self).joined(separator: " · ")
    }
}
