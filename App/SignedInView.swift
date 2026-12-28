import EphyraCore
import SwiftUI

/// Everything that belongs to one account: its music, artwork and player.
struct SignedInView: View {
    /// A song or album to add to a playlist.
    private struct PlaylistRequest: Identifiable {
        let id: ItemID
    }

    private let services: AccountServices
    private let onUnauthorized: () -> Void

    @State private var lyrics: SongLyrics
    @State private var recentSearches: RecentSearches
    @State private var pins: Pins
    @State private var libraries: MusicLibraries
    @State private var transition = PlayerTransition()
    @State private var tabBar = TabBarState()
    @State private var queueToast = QueueToast()
    @State private var editedPlaylists = EditedPlaylists()
    @State private var tab = AppTab.home
    @State private var playlistRequest: PlaylistRequest?
    /// The pages open in each tab.
    @State private var paths: [AppTab: NavigationPath] = [:]
    @Environment(AccountManager.self) private var accounts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.highlight) private var highlight

    /// - Parameter findsLyricsOnline: Whether to look for lyrics beyond the server.
    init(services: AccountServices, findsLyricsOnline: Bool = true, onUnauthorized: @escaping () -> Void) {
        self.services = services
        self.onUnauthorized = onUnauthorized
        let repository = services.repository
        let dataDirectory = services.dataDirectory
        _lyrics = State(initialValue: SongLyrics(
            finder: LyricsFinder(repository: repository, isOnline: findsLyricsOnline, settings: services.settings)
        ))
        _recentSearches = State(initialValue: RecentSearches(
            file: services.cacheDirectory.appending(path: "searches.json")
        ))
        _pins = State(initialValue: Pins(file: dataDirectory.appending(path: "pins.json")))
        _libraries = State(initialValue: MusicLibraries(
            repository: repository, file: dataDirectory.appending(path: "libraries.json"),
            homeCache: HomeView.cacheFile(in: services.cacheDirectory)
        ))
    }

    private var repository: any AccountServices.Repository { services.repository }
    private var settings: AppSettings { services.settings }
    private var player: Player { services.player }
    private var downloads: Downloads { services.downloads }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding { paths[tab] ?? NavigationPath() } set: { paths[tab] = $0 }
    }

    /// Opens a page in the current tab.
    private func open(_ page: any Hashable) {
        paths[tab, default: NavigationPath()].append(page)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(
                    repository: repository, cacheDirectory: services.cacheDirectory, path: path(for: .home),
                    onRecentlyPlayed: { services.widgets.update(albums: $0, hasCurrent: player.current != nil) },
                    onUnauthorized: onUnauthorized
                )
                .id(libraries.revision)
                .background { TabBarFinder(state: tabBar) }
                .tint(Color.primary)
            }
            Tab("Library", systemImage: symbol("music.note.square.stack.fill", or: "square.stack.fill"), value: AppTab.library) {
                LibraryView(repository: repository, path: path(for: .library))
                    .id(libraries.revision)
                    .tint(Color.primary)
            }
            Tab("Downloads", systemImage: "arrow.down.circle.fill", value: AppTab.downloads) {
                DownloadsView(
                    repository: repository, isCellular: { services.network.isCellular }, path: path(for: .downloads)
                )
                .tint(Color.primary)
            }
            // The role keeps it on screen, as a button of its own, while the bar is minimized. iOS 26 always sets it
            // apart from the other tabs.
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                SearchView(repository: repository, recent: recentSearches, path: path(for: .search))
                    .id(libraries.revision)
                    .tint(Color.primary)
            }
        }
        // For the current tab. The pages set their own.
        .tint(highlight)
        .tabBarMinimizeBehavior(tabBar.minimizeBehavior)
        .miniPlayer(isShown: player.current != nil)
        .environment(\.pausesScrollingText, transition.isCovering)
        .accessibilityHidden(transition.isOpen)
    }

    /// The tabs with everything on top of them.
    private var content: some View {
        tabs
            // Below the full player.
            .queueMessages()
            .overlay {
                // Always there, so that it can follow a finger at once.
                if player.current != nil {
                    NowPlayingView(repository: repository, lyrics: lyrics)
                        .environment(\.pausesScrollingText, !transition.isOpen)
                        .playerCard()
                        .transition(.identity)
                }
            }
            .sheet(item: $playlistRequest) { request in
                PlaylistPicker(item: request.id, repository: repository)
                    // Like the player below it.
                    .preferredColorScheme(transition.isOpen ? .dark : nil)
            }
            // For the status bar. Only once the player hides the rest of the app.
            .preferredColorScheme(transition.isSettledOpen ? .dark : nil)
            .onChange(of: reduceMotion, initial: true) {
                transition.reduceMotion = reduceMotion
                tabBar.reduceMotion = reduceMotion
            }
            .onChange(of: player.current != nil, initial: true) { tabBar.hasPlayer = $1 }
            .onChange(of: tab) { tabBar.scrolled(down: false) }
    }

    var body: some View {
        content
            .onChange(of: settings.downloadsOverCellular) { downloads.applySettings() }
            .onChange(of: settings.downloadQuality) { downloads.applySettings() }
            .onChange(of: settings.autoplay) { player.setAutoplay($1) }
            .onChange(of: settings.levelsVolume) { player.applySettings() }
            .onChange(of: settings.reportsPlays) { player.applySettings() }
            .environment(transition)
            .environment(tabBar)
            .environment(queueToast)
            .environment(editedPlaylists)
            .environment(services.artwork)
            .environment(player)
            .environment(services.favorites)
            .environment(pins)
            .environment(libraries)
            .environment(downloads)
            .environment(recentSearches)
            .environment(\.openPage, open)
            .environment(\.addToPlaylist) { playlistRequest = PlaylistRequest(id: $0) }
            .environment(\.signInExpired, onUnauthorized)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                async let refreshedImage: Void = accounts.refreshProfileImage()
                async let startedDownloads: Void = downloads.start()
                await libraries.refresh()
                await startedDownloads
                await refreshedImage
            }
            .onAppear { services.start() }
            // Switching accounts or signing out removes this view.
            .onDisappear { AppModel.shared.stop(services) }
    }
}
