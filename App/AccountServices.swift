import EphyraCore
import EphyraPlatform
import UIKit

/// What plays the music of one account. Lives outside of the views, because a widget can start music while the app has
/// nothing on screen.
@MainActor
final class AccountServices {
    typealias Repository = MusicRepository & PlaybackSource

    let account: Account.ID
    let settings: AppSettings
    let cacheDirectory: URL
    let dataDirectory: URL
    /// The server, or the downloads while it does not answer.
    let repository: any Repository
    let downloads: Downloads
    let network: NetworkMonitor
    let artwork: ArtworkSource
    let player: Player
    let favorites: Favorites
    let widgets: WidgetPublisher
    private let controls: SystemControls

    private var isRunning = false
    private var terminationObserver: (any NSObjectProtocol)?
    /// Counts what widgets asked to play, so that a slow answer cannot replace a later choice.
    private var requests = 0

    /// - Parameter downloader: Nil for the one of the system.
    init(
        account: Account.ID, repository server: any Repository, settings: AppSettings, cacheDirectory: URL,
        dataDirectory: URL, downloader: (any FileDownloader)? = nil
    ) {
        self.account = account
        self.settings = settings
        self.cacheDirectory = cacheDirectory
        self.dataDirectory = dataDirectory
        let downloads = Downloads(
            source: server, folder: dataDirectory, downloader: downloader ?? BackgroundDownloader.shared,
            settings: settings
        )
        self.downloads = downloads
        let repository = OfflineRepository(server: server, downloads: downloads)
        self.repository = repository
        let artwork = ArtworkSource(
            repository: repository, loader: ArtworkLoader(directory: cacheDirectory.appending(path: "Artwork")),
            downloads: downloads
        )
        self.artwork = artwork
        let network = NetworkMonitor()
        self.network = network
        var conditions = PlaybackConditions()
        conditions.isCellular = { network.isCellular }
        conditions.isOffline = { network.isOffline }
        conditions.localAudio = { downloads.audio(for: $0) }
        player = Player(engine: AVPlayerEngine(), source: repository, settings: settings, conditions: conditions)
        let favorites = Favorites(repository: repository, player: player)
        self.favorites = favorites
        let widgets = WidgetPublisher(account: account) {
            await artwork.image(for: $0, pixels: ArtworkView.cardPixels)
        }
        self.widgets = widgets
        controls = SystemControls(
            artworkImage: { await artwork.image(for: $0, pixels: 1000) },
            isFavorite: favorites.contains, setFavorite: { favorites.set($0, for: $1) },
            onUpdate: { widgets.update(track: $0.current, isPlaying: $0.isPlaying) }
        )
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        controls.connect(to: player)
        // Otherwise the widgets would go on to say that music plays.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [widgets] _ in
            MainActor.assumeIsolated { widgets.update(track: nil, isPlaying: false) }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        player.stop()
        downloads.stop()
        controls.disconnect()
        terminationObserver.map(NotificationCenter.default.removeObserver)
        terminationObserver = nil
    }

    func perform(_ action: WidgetAction) async throws {
        requests += 1
        switch action {
        case .pause: player.pause()
        case .play(let music): try await play(music, request: requests)
        }
    }

    private func play(_ music: WidgetMusic, request: Int) async throws {
        // The widget can still show another account for a moment.
        guard (music.album ?? music.track)?.serverID == account.serverID else { return }
        if let current = player.current, music.track.map({ $0 == current.id }) ?? (music.album == current.albumID) {
            return player.resume()
        }
        // Finds the songs on the device.
        await downloads.start()
        let tracks = if let album = music.album {
            try await repository.tracks(inAlbum: album)
        } else {
            try await repository.items([music.track].compactMap(\.self)).compactMap { item -> Track? in
                if case .track(let track) = item { track } else { nil }
            }
        }
        guard request == requests else { return }
        player.playKeepingAdded(
            tracks, startingAt: tracks.firstIndex { $0.id == music.track } ?? 0, from: tracks.first?.albumTitle
        )
    }
}
