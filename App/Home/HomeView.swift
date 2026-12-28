import EphyraCore
import EphyraPlatform
import SwiftUI

struct HomeView: View {
    private let repository: any MusicRepository
    private let onUnauthorized: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var home: HomeModel
    @State private var artwork: ArtworkSource

    init(repository: any MusicRepository, cacheDirectory: URL, onUnauthorized: @escaping () -> Void) {
        self.repository = repository
        self.onUnauthorized = onUnauthorized
        _home = State(initialValue: HomeModel(
            repository: repository, cacheFile: cacheDirectory.appending(path: "home.json")
        ))
        _artwork = State(initialValue: ArtworkSource(
            repository: repository, loader: ArtworkLoader(directory: cacheDirectory.appending(path: "Artwork"))
        ))
    }

    private var shelves: [(section: HomeSection, shelf: Shelf)] {
        HomeSection.allCases.map { ($0, home[$0]) }
    }

    /// Set when nothing at all could be loaded.
    private var totalFailure: (any Error)? {
        shelves.allSatisfy { $0.shelf.items == nil && $0.shelf.failure != nil } ? shelves.first?.shelf.failure : nil
    }

    /// Set when older items are on screen because the latest refresh failed.
    private var refreshFailure: (any Error)? {
        shelves.lazy.filter { $0.shelf.items?.isEmpty == false }.compactMap(\.shelf.failure).first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    if let refreshFailure, let message = errorMessage(for: refreshFailure) {
                        Label("Showing saved music. \(message)", systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                    if totalFailure == nil {
                        ForEach(shelves, id: \.section) { section, shelf in
                            // An empty section is hidden.
                            if shelf.items?.isEmpty != true {
                                ShelfView(section: section, shelf: shelf) {
                                    await home.retry(section)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .overlay { emptyState }
            .navigationTitle("Home")
            .toolbar { AccountsButton() }
            .navigationDestination(for: HomeSection.self) { section in
                if section == .playlists {
                    PlaylistsView(repository: repository)
                } else {
                    FavoritesView(repository: repository)
                }
            }
            .refreshable { await home.refresh() }
        }
        .environment(artwork)
        // Refreshes on launch and whenever the app comes back to the front.
        .task(id: scenePhase) {
            if scenePhase == .active {
                await home.refresh()
            }
        }
        .onChange(of: home.isUnauthorized) { _, isUnauthorized in
            if isUnauthorized { onUnauthorized() }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let totalFailure, let message = errorMessage(for: totalFailure) {
            ContentUnavailableView {
                Label("Could Not Load Music", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await home.refresh() } }
            }
        } else if shelves.allSatisfy({ $0.shelf.items?.isEmpty == true }) {
            ContentUnavailableView(
                "No Music", systemImage: "music.note", description: Text("Music on your server will appear here.")
            )
        }
    }
}
