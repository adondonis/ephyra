import EphyraCore
import SwiftUI

struct HomeView: View {
    private let repository: any MusicRepository
    private let onRecentlyPlayed: ([Album]) -> Void
    private let onUnauthorized: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettings.self) private var settings
    @Binding private var path: NavigationPath
    @State private var home: HomeModel

    init(
        repository: any MusicRepository, cacheDirectory: URL, path: Binding<NavigationPath>,
        onRecentlyPlayed: @escaping ([Album]) -> Void, onUnauthorized: @escaping () -> Void
    ) {
        self.repository = repository
        self.onRecentlyPlayed = onRecentlyPlayed
        self.onUnauthorized = onUnauthorized
        _path = path
        _home = State(initialValue: HomeModel(
            repository: repository, cacheFile: Self.cacheFile(in: cacheDirectory)
        ))
    }

    static func cacheFile(in directory: URL) -> URL { directory.appending(path: "home.json") }

    private func refresh() async {
        // The widgets show what was played, even if Home does not.
        let hidden: [HomeSection] = settings.homeSections.contains(.recentlyPlayed) ? [] : [.recentlyPlayed]
        await home.refresh(settings.homeSections + hidden)
        let played = home[.recentlyPlayed]
        guard played.failure == nil, !Task.isCancelled, let items = played.items else { return }
        onRecentlyPlayed(items.compactMap { if case .album(let album) = $0 { album } else { nil } })
    }

    private var shelves: [(section: HomeSection, shelf: Shelf)] {
        settings.homeSections.map { ($0, home[$0]) }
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
        NavigationStack(path: $path) {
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
            .scrollingMovesTabBar()
            .overlay { emptyState }
            .navigationTitle("Home")
            // On one line with the account button.
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbar() }
            .musicDestinations(repository: repository)
            .refreshable { await refresh() }
        }
        // Refreshes on launch and whenever the app comes back to the front.
        .task(id: scenePhase) {
            if scenePhase == .active {
                await refresh()
            }
        }
        // Loads a section that was just turned on.
        .onChange(of: settings.homeSections) { Task { await refresh() } }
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
                Button("Try Again") { Task { await refresh() } }
            }
        } else if shelves.allSatisfy({ $0.shelf.items?.isEmpty == true }) {
            ContentUnavailableView(
                "No Music", systemImage: "music.note", description: Text("Music on your server will appear here.")
            )
        }
    }
}
