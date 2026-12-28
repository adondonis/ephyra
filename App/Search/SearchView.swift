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
            ScrollView {
                // Older results stay on screen while typing.
                if !query.isEmpty, failure == nil, let results = found?.results {
                    list(results)
                } else if query.isEmpty, !recent.items.isEmpty {
                    recentList
                }
            }
            .scrollingMovesTabBar()
            // Without content it has no width, which would leave none for the overlay either.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { status }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Search")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { AccountsToolbar() }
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

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recently Searched")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") {
                    withAnimation(Motion.tap) { recent.clear() }
                }
                .accessibilityLabel("Clear Recent Searches")
            }
            VStack(spacing: 0) {
                ForEach(recent.items) { item in
                    Button { open(item) } label: { RecentRow(item: item) }
                        .buttonStyle(.plain)
                    Divider()
                }
            }
        }
        .padding()
    }

    private func open(_ item: SearchItem) {
        switch item {
        case .artist(let artist): openPage(artist)
        case .album(let album): openPage(HomeItem.album(album))
        case .playlist(let playlist): openPage(HomeItem.playlist(playlist))
        case .track(let track): player.play([track], from: String(localized: "Search"))
        }
    }

    private func remember(_ item: HomeItem) {
        switch item {
        case .album(let album): recent.add(.album(album))
        case .playlist(let playlist): recent.add(.playlist(playlist))
        }
    }

    private func list(_ results: SearchResults) -> some View {
        LazyVStack(alignment: .leading, spacing: 28) {
            if !results.artists.isEmpty {
                section("Artists") {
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
            }
            if !results.albums.isEmpty {
                section("Albums") { CardRow(items: results.albums.map(HomeItem.album), onOpen: remember) }
            }
            if !results.tracks.isEmpty {
                section("Songs") {
                    rows(results.tracks) { track in
                        TrackButton(track: track, artist: track.artist) {
                            recent.add(.track(track))
                            player.play([track], from: String(localized: "Search"))
                        } leading: {
                            ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 4)
                                .frame(width: 44)
                        }
                    }
                }
            }
            if !results.playlists.isEmpty {
                section("Playlists") { CardRow(items: results.playlists.map(HomeItem.playlist), onOpen: remember) }
            }
        }
        .padding(.vertical)
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal)
            content()
        }
    }

    private func rows<Item: Identifiable>(
        _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View
    ) -> some View {
        VStack(spacing: 8) {
            ForEach(items) { item in
                row(item)
                Divider()
            }
        }
        .padding(.horizontal)
    }
}

/// Something found earlier, with what kind of thing it is.
private struct RecentRow: View {
    let item: SearchItem

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(
                artwork: artwork, pixels: 150, cornerRadius: isArtist ? 24 : 4, isFavorites: item.id.isFavorites
            )
            .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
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

    private var artwork: Artwork? {
        switch item {
        case .artist(let artist): artist.artwork
        case .album(let album): album.artwork
        case .track(let track): track.artwork
        case .playlist(let playlist): playlist.artwork
        }
    }

    private var title: String {
        switch item {
        case .artist(let artist): artist.name
        case .album(let album): album.title
        case .track(let track): track.title
        case .playlist(let playlist): playlist.title
        }
    }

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
