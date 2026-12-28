import EphyraCore
import EphyraPlatform
import SwiftUI

/// Where artwork comes from for the account on screen.
@MainActor @Observable
final class ArtworkSource {
    private let repository: any MusicRepository
    private let loader: ArtworkLoader

    init(repository: any MusicRepository, loader: ArtworkLoader) {
        self.repository = repository
        self.loader = loader
    }

    func cachedImage(for artwork: Artwork, pixels: Int) -> UIImage? {
        loader.cachedImage(at: repository.artworkURL(for: artwork, pixels: pixels))
    }

    func image(for artwork: Artwork, pixels: Int) async -> UIImage? {
        await loader.image(at: repository.artworkURL(for: artwork, pixels: pixels))
    }
}

/// Square artwork that fills the width it is given.
struct ArtworkView: View {
    let artwork: Artwork?
    /// One size for all cards, so every screen shares the same cached files.
    var pixels = 600

    @Environment(ArtworkSource.self) private var source
    @State private var loaded: UIImage?

    var body: some View {
        let image = loaded ?? artwork.flatMap { source.cachedImage(for: $0, pixels: pixels) }
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Image(systemName: "music.note")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
            .task(id: artwork) {
                loaded = nil
                if let artwork {
                    loaded = await source.image(for: artwork, pixels: pixels)
                }
            }
    }
}
