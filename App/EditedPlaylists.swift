import EphyraCore
import Observation

/// Playlists as they are since the user edited them, for pages and cards that loaded before that.
@MainActor @Observable
final class EditedPlaylists {
    private var latest: [ItemID: Playlist] = [:]
    /// Goes up with every edit, because lists may have another order then.
    private(set) var revision = 0

    func latest(_ playlist: Playlist) -> Playlist {
        guard var edited = latest[playlist.id] else { return playlist }
        // Songs come and go without an edit.
        edited.trackCount = playlist.trackCount
        return edited
    }

    func latest(_ item: HomeItem) -> HomeItem {
        if case .playlist(let playlist) = item { .playlist(latest(playlist)) } else { item }
    }

    func add(_ playlist: Playlist) {
        latest[playlist.id] = playlist
        revision += 1
    }
}
