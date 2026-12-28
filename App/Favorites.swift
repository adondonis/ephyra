import EphyraCore
import Observation

/// Changes favorites, and remembers the changes for pages that loaded before them.
@MainActor @Observable
final class Favorites {
    private let repository: any MusicRepository
    private let player: Player
    private var changes: [ItemID: Bool] = [:]

    init(repository: any MusicRepository, player: Player) {
        self.repository = repository
        self.player = player
    }

    func contains(_ track: Track) -> Bool { changes[track.id] ?? track.isFavorite }
    func contains(_ artist: Artist) -> Bool { changes[artist.id] ?? artist.isFavorite ?? false }
    func contains(_ album: Album) -> Bool { changes[album.id] ?? album.isFavorite }

    /// Shows the change at once, and takes it back if the server does not accept it.
    func set(_ isFavorite: Bool, for id: ItemID) {
        show(isFavorite, for: id)
        Task {
            do {
                try await repository.setFavorite(isFavorite, for: id)
            } catch {
                show(!isFavorite, for: id)
            }
        }
    }

    /// Shows what the server already knows.
    func show(_ isFavorite: Bool, for id: ItemID) {
        changes[id] = isFavorite
        player.setFavorite(isFavorite, for: id)
    }
}
