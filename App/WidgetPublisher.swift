import EphyraCore
import UIKit
import WidgetKit

/// Keeps the widgets up to date with the music of one account.
@MainActor
final class WidgetPublisher {
    private let store = WidgetStore.shared
    private let artworkImage: (Artwork) async -> UIImage?
    private var content: WidgetContent
    /// What was written last.
    private var published: WidgetContent?
    private var savingImages: Task<Void, Never>?
    /// Set once the widgets belong to another account.
    var isReplaced = false

    /// Enough for the largest cover in a widget. Widgets may only use little memory.
    private static let pixels: CGFloat = 400

    init(account: Account.ID, artworkImage: @escaping (Artwork) async -> UIImage?) {
        self.artworkImage = artworkImage
        published = store?.content()
        content = published.flatMap { $0.account == account ? $0 : nil } ?? WidgetContent(account: account)
    }

    func update(track: Track?, isPlaying: Bool) {
        content.update(track: track, isPlaying: isPlaying)
        publish()
    }

    /// - Parameter hasCurrent: Whether there is a song in the player.
    func update(albums: [Album], hasCurrent: Bool) {
        content.update(albums: albums, hasCurrent: hasCurrent)
        publish()
    }

    func clear() {
        savingImages?.cancel()
        published = nil
        store?.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func publish() {
        guard !isReplaced, let store, content != published, (try? store.save(content)) != nil else { return }
        published = content
        WidgetCenter.shared.reloadAllTimelines()

        savingImages?.cancel()
        let missing = content.artworks.filter { !store.hasImage(for: $0) }
        guard !missing.isEmpty else { return }
        savingImages = Task {
            for artwork in missing {
                guard let image = await artworkImage(artwork) else { continue }
                let size = CGSize(width: Self.pixels, height: Self.pixels)
                guard let jpeg = await image.byPreparingThumbnail(ofSize: size)?.jpegData(compressionQuality: 0.85),
                      !Task.isCancelled else { continue }
                try? store.save(jpeg, for: artwork)
            }
            if !Task.isCancelled { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}
