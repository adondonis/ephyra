import EphyraCore
import SwiftUI

/// The music that is kept on the device: what is still loading, then the songs, albums and playlists.
struct DownloadsView: View {
    private enum Page: Hashable { case songs }

    let repository: any MusicRepository
    let isCellular: () -> Bool
    @Binding var path: NavigationPath

    @Environment(Downloads.self) private var downloads
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let unfinished = downloads.items.filter { downloads.state(of: $0.id) != .done }
        let cards = downloads.items.filter { downloads.state(of: $0.id) == .done }.compactMap(\.item.homeItem)
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if !unfinished.isEmpty {
                        inProgress(unfinished)
                    }
                    if downloads.audioBytes > 0 {
                        songsLink
                    }
                    if !cards.isEmpty {
                        CardGrid(items: cards)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical)
            }
            .scrollingMovesTabBar()
            // Without content it has no width, which would leave none for the overlay either.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if downloads.items.isEmpty {
                    ContentUnavailableView(
                        "No Downloads", systemImage: "arrow.down.circle",
                        description: Text("Albums, playlists and songs you download will appear here, and play without a connection.")
                    )
                }
            }
            .navigationTitle("Downloads")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbar() }
            .navigationDestination(for: Page.self) { _ in DownloadedSongsView() }
            .musicDestinations(repository: repository)
        }
        .animation(Motion.tap, value: downloads.items.map(\.id))
    }

    private var songsLink: some View {
        NavigationLink(value: Page.songs) {
            HStack(spacing: 16) {
                Image(systemName: "music.note")
                    .font(.title2)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text("Songs")
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func inProgress(_ items: [DownloadedItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("In Progress")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if isCellular(), !settings.downloadsOverCellular {
                Label("Waiting for Wi-Fi", systemImage: "wifi")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(items) { UnfinishedRow(item: $0.item) }
        }
    }
}

private struct UnfinishedRow: View {
    let item: SearchItem

    @Environment(Downloads.self) private var downloads
    @Environment(\.openPage) private var openPage

    private var detail: String {
        if downloads.state(of: item.id) == .failed, let failure = downloads.failure(of: item.id) {
            return errorMessage(for: failure) ?? ""
        }
        guard let count = downloads.songCount(of: item.id) else { return String(localized: "Preparing") }
        return String(localized: "\(count.downloaded) of \(songCount(count.all))")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if let page = item.page { openPage(page) }
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(artwork: item.artwork, pixels: 150, cornerRadius: 5, isFavorites: item.id.isFavorites)
                        .frame(width: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .lineLimit(1)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            DownloadButton(item: item, size: 32)
                .buttonStyle(PressableStyle())
        }
    }
}

/// Every downloaded song, also those of albums and playlists.
private struct DownloadedSongsView: View {
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player

    var body: some View {
        let tracks = downloads.allTracks
        let source = String(localized: "Downloads")
        List {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                TrackButton(track: track, artist: track.artist) {
                    player.play(tracks, startingAt: index, from: source)
                } leading: {
                    ArtworkView(artwork: track.artwork, pixels: 150, cornerRadius: 4)
                        .frame(width: 44)
                }
                .swipesToQueue(track)
            }
        }
        .listStyle(.plain)
        .scrollingMovesTabBar()
        .overlay {
            if tracks.isEmpty { ContentUnavailableView("No Songs", systemImage: "music.note") }
        }
        .navigationTitle("Songs")
        .toolbarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Shuffle", systemImage: "shuffle") { player.shuffle(tracks, from: source) }
                    .disabled(tracks.isEmpty)
            }
        }
    }
}

private extension SearchItem {
    /// Nil for what has no card.
    var homeItem: HomeItem? {
        switch self {
        case .album(let album): .album(album)
        case .playlist(let playlist): .playlist(playlist)
        case .artist, .track: nil
        }
    }
}
