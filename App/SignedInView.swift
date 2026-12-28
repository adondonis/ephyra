import EphyraCore
import EphyraPlatform
import SwiftUI

/// Everything that belongs to one account: its music, artwork and player.
struct SignedInView: View {
    typealias Repository = MusicRepository & PlaybackSource

    /// A song or album to add to a playlist.
    private struct PlaylistRequest: Identifiable {
        let id: ItemID
    }

    private let repository: any Repository
    private let settings: AppSettings
    private let cacheDirectory: URL
    private let onUnauthorized: () -> Void

    @State private var artwork: ArtworkSource
    @State private var lyrics: SongLyrics
    @State private var player: Player
    @State private var favorites: Favorites
    @State private var controls: SystemControls
    @State private var recentSearches: RecentSearches
    @State private var pins: Pins
    @State private var libraries: MusicLibraries
    @State private var transition = PlayerTransition()
    @State private var tabBar = TabBarState()
    @State private var tab = AppTab.home
    @State private var playlistRequest: PlaylistRequest?
    /// The pages open in each tab.
    @State private var paths: [AppTab: NavigationPath] = [:]
    @Environment(AccountManager.self) private var accounts
    @Environment(\.scenePhase) private var scenePhase

    /// - Parameter findsLyricsOnline: Whether to look for lyrics beyond the server.
    init(
        repository: any Repository, settings: AppSettings, cacheDirectory: URL, dataDirectory: URL,
        findsLyricsOnline: Bool = true, onUnauthorized: @escaping () -> Void
    ) {
        self.repository = repository
        self.settings = settings
        self.cacheDirectory = cacheDirectory
        self.onUnauthorized = onUnauthorized
        let artwork = ArtworkSource(
            repository: repository, loader: ArtworkLoader(directory: cacheDirectory.appending(path: "Artwork"))
        )
        _artwork = State(initialValue: artwork)
        _lyrics = State(initialValue: SongLyrics(
            finder: LyricsFinder(repository: repository, isOnline: findsLyricsOnline, settings: settings)
        ))
        let network = NetworkMonitor()
        let player = Player(
            engine: AVPlayerEngine(), source: repository, settings: settings, isCellular: { network.isCellular }
        )
        _player = State(initialValue: player)
        let favorites = Favorites(repository: repository, player: player)
        _favorites = State(initialValue: favorites)
        _recentSearches = State(initialValue: RecentSearches(file: cacheDirectory.appending(path: "searches.json")))
        _pins = State(initialValue: Pins(file: dataDirectory.appending(path: "pins.json")))
        _libraries = State(initialValue: MusicLibraries(
            repository: repository, file: dataDirectory.appending(path: "libraries.json"),
            homeCache: HomeView.cacheFile(in: cacheDirectory)
        ))
        _controls = State(initialValue: SystemControls(
            artworkImage: { await artwork.image(for: $0, pixels: 1000) },
            isFavorite: favorites.contains, setFavorite: { favorites.set($0, for: $1) }
        ))
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding { paths[tab] ?? NavigationPath() } set: { paths[tab] = $0 }
    }

    /// Opens a page in the current tab.
    private func open(_ page: any Hashable) {
        // Downloads has no pages for music on the server.
        if tab == .downloads { tab = .library }
        paths[tab, default: NavigationPath()].append(page)
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(
                    repository: repository, cacheDirectory: cacheDirectory, path: path(for: .home),
                    onUnauthorized: onUnauthorized
                )
                .id(libraries.revision)
                .background { TabBarFinder(state: tabBar) }
            }
            Tab("Library", systemImage: symbol("music.note.square.stack.fill", or: "square.stack.fill"), value: AppTab.library) {
                LibraryView(repository: repository, path: path(for: .library))
                    .id(libraries.revision)
            }
            Tab("Downloads", systemImage: "arrow.down.circle.fill", value: AppTab.downloads) {
                DownloadsView()
            }
            // The role keeps it on screen while the bar is minimized.
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                SearchView(repository: repository, recent: recentSearches, path: path(for: .search))
                    .id(libraries.revision)
            }
        }
        .tabBarMinimizeBehavior(tabBar.minimizeBehavior)
        .miniPlayer(isShown: player.current != nil)
        .environment(\.pausesScrollingText, transition.isCovering)
        .accessibilityHidden(transition.isOpen)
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
        .onChange(of: settings.autoplay) { player.setAutoplay($1) }
        .onChange(of: settings.levelsVolume) { player.applySettings() }
        .onChange(of: settings.reportsPlays) { player.applySettings() }
        .onChange(of: tab) { tabBar.scrolled(down: false) }
        .environment(transition)
        .environment(tabBar)
        .environment(artwork)
        .environment(player)
        .environment(favorites)
        .environment(pins)
        .environment(libraries)
        .environment(recentSearches)
        .environment(\.openPage, open)
        .environment(\.addToPlaylist) { playlistRequest = PlaylistRequest(id: $0) }
        .environment(\.signInExpired, onUnauthorized)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            async let refreshedImage: Void = accounts.refreshProfileImage()
            await libraries.refresh()
            await refreshedImage
        }
        .onAppear { controls.connect(to: player) }
        // Switching accounts or signing out removes this view.
        .onDisappear {
            player.stop()
            controls.disconnect()
        }
    }
}
