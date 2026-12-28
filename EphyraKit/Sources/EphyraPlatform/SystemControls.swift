#if os(iOS)
import EphyraCore
import MediaPlayer

/// Connects a player to the lock screen, Control Center and headphone buttons.
@MainActor
public final class SystemControls: NowPlayingDisplay {
    private let artworkImage: (Artwork) async -> UIImage?
    private let isFavorite: (Track) -> Bool
    private let setFavorite: (Bool, ItemID) -> Void
    private let onUpdate: (Player) -> Void
    private var artwork: (id: Artwork, image: MPMediaItemArtwork)?
    private var loadingArtwork: Task<Void, Never>?
    private var targets: [(MPRemoteCommand, Any)] = []

    /// - Parameter onUpdate: Called with every change, for anything else that shows what is playing.
    public init(
        artworkImage: @escaping (Artwork) async -> UIImage?, isFavorite: @escaping (Track) -> Bool,
        setFavorite: @escaping (Bool, ItemID) -> Void, onUpdate: @escaping (Player) -> Void
    ) {
        self.artworkImage = artworkImage
        self.isFavorite = isFavorite
        self.setFavorite = setFavorite
        self.onUpdate = onUpdate
    }

    public func connect(to player: Player) {
        disconnect()
        player.display = self
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand, player) { player, _ in player.resume() }
        add(center.pauseCommand, player) { player, _ in player.pause() }
        add(center.togglePlayPauseCommand, player) { player, _ in player.togglePlaying() }
        add(center.nextTrackCommand, player) { player, _ in player.next() }
        add(center.previousTrackCommand, player) { player, _ in player.previous() }
        add(center.changePlaybackPositionCommand, player) { player, position in
            if let position { player.seek(to: position) }
        }
        // iOS decides where to show this one.
        add(center.likeCommand, player) { [weak self] player, _ in
            guard let self, let track = player.current else { return }
            setFavorite(!isFavorite(track), track.id)
        }
        update(from: player)
    }

    public func disconnect() {
        for (command, target) in targets {
            command.removeTarget(target)
        }
        targets = []
        MPRemoteCommandCenter.shared().likeCommand.isEnabled = false
        loadingArtwork?.cancel()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    public func update(from player: Player) {
        onUpdate(player)
        let like = MPRemoteCommandCenter.shared().likeCommand
        like.isEnabled = player.current != nil
        guard let track = player.current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = player.queue?.hasNext == true
        like.isActive = isFavorite(track)
        like.localizedTitle = like.isActive
            ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")
        like.localizedShortTitle = String(localized: "Favorite")
        if artwork?.id != track.artwork {
            artwork = nil
            loadArtwork(for: track, player: player)
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.position,
            // The system moves the time forward by itself at this rate.
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? 1.0 : 0.0,
        ]
        info[MPMediaItemPropertyArtist] = track.artist
        info[MPMediaItemPropertyAlbumTitle] = track.albumTitle
        info[MPMediaItemPropertyArtwork] = artwork?.image
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for track: Track, player: Player) {
        loadingArtwork?.cancel()
        guard let id = track.artwork else { return }
        loadingArtwork = Task { [weak self, weak player] in
            guard let image = await self?.artworkImage(id), !Task.isCancelled,
                  let self, let player, player.current?.artwork == id
            else { return }
            // The system calls this from its own queue.
            artwork = (id, MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image })
            update(from: player)
        }
    }

    private func add(
        _ command: MPRemoteCommand, _ player: Player,
        action: @escaping @MainActor @Sendable (Player, TimeInterval?) -> Void
    ) {
        command.isEnabled = true
        let target = command.addTarget { @Sendable [weak player] event in
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            Task { @MainActor in
                if let player { action(player, position) }
            }
            return .success
        }
        targets.append((command, target))
    }
}
#endif
