import EphyraCore
import EphyraPlatform
import SwiftUI

/// Where artwork comes from for the account on screen.
@MainActor @Observable
final class ArtworkSource {
    private let repository: any MusicRepository
    private let loader: ArtworkLoader
    private let downloads: Downloads
    @ObservationIgnored private var backgrounds: [Artwork: Color] = [:]

    init(repository: any MusicRepository, loader: ArtworkLoader, downloads: Downloads) {
        self.repository = repository
        self.loader = loader
        self.downloads = downloads
    }

    func cachedImage(for artwork: Artwork, pixels: Int) -> UIImage? {
        loader.cachedImage(at: repository.artworkURL(for: artwork, pixels: pixels))
    }

    func image(for artwork: Artwork, pixels: Int) async -> UIImage? {
        await loader.image(
            at: repository.artworkURL(for: artwork, pixels: pixels),
            or: downloads.artworkFile(for: artwork).map { ($0, pixels) }
        )
    }

    func cachedImage(at url: URL) -> UIImage? { loader.cachedImage(at: url) }
    func image(at url: URL) async -> UIImage? { await loader.image(at: url) }

    var storedBytes: Int { loader.storedBytes }
    func clear() { loader.clear() }

    /// A dark version of the artwork's main color, if the artwork is ready.
    func cachedBackground(for artwork: Artwork) -> Color? {
        if let color = backgrounds[artwork] { return color }
        return cachedImage(for: artwork, pixels: ArtworkView.cardPixels).flatMap { background(for: artwork, in: $0) }
    }

    func background(for artwork: Artwork) async -> Color? {
        if let color = cachedBackground(for: artwork) { return color }
        return await image(for: artwork, pixels: ArtworkView.cardPixels).flatMap { background(for: artwork, in: $0) }
    }

    private func background(for artwork: Artwork, in image: UIImage) -> Color? {
        guard let color = image.smallPixels.flatMap(BackgroundColor.init(dominantIn:)) else { return nil }
        backgrounds[artwork] = Color(red: color.red, green: color.green, blue: color.blue)
        return backgrounds[artwork]
    }
}

private extension UIImage {
    /// The image shrunk to a few pixels, as red, green, blue and alpha bytes.
    var smallPixels: [UInt8]? {
        let side = 40
        guard let cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        return Array(UnsafeRawBufferPointer(start: data, count: side * side * 4))
    }
}

/// Square artwork that fills the width it is given.
struct ArtworkView: View {
    let artwork: Artwork?
    var pixels = Self.cardPixels
    var cornerRadius: CGFloat = 8
    /// For the favorite songs, which have no image on the server.
    var isFavorites = false

    /// One size for all cards, so every screen shares the same cached files.
    static let cardPixels = 600

    @Environment(ArtworkSource.self) private var source
    @State private var loaded: UIImage?

    var body: some View {
        // The card's image stands in while a larger one loads.
        let image = loaded ?? artwork.flatMap {
            source.cachedImage(for: $0, pixels: pixels) ?? source.cachedImage(for: $0, pixels: Self.cardPixels)
        }
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if isFavorites {
                    FavoritesCover()
                } else {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        Image(systemName: "music.note")
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(0.2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .animation(Motion.detail, value: image == nil)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
            .task(id: artwork) {
                loaded = nil
                if let artwork {
                    loaded = await source.image(for: artwork, pixels: pixels)
                }
            }
    }
}

/// The cover of the favorite songs: a star on a color of its own.
struct FavoritesCover: View {
    /// Dark enough for the page behind the cover.
    static let background = Color(red: 0.3, green: 0.05, blue: 0.12)

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.85, green: 0.1, blue: 0.3)],
                startPoint: .top, endPoint: .bottom
            )
            Image(systemName: "star.fill")
                .resizable()
                .scaledToFit()
                .scaleEffect(0.45)
                .foregroundStyle(.white)
        }
    }
}
