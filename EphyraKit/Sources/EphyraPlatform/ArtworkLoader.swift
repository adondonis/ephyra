#if os(iOS)
import UIKit

/// Loads artwork, keeping files on disk and recently shown images in memory.
@MainActor
public final class ArtworkLoader {
    private let session: URLSession
    private let files: URLCache
    private let decoded = NSCache<NSURL, UIImage>()

    /// `directory` holds the files. The system trims them, oldest first, to stay under the limit.
    public init(directory: URL) {
        let configuration = URLSessionConfiguration.ephemeral
        files = URLCache(memoryCapacity: 0, diskCapacity: 300_000_000, directory: directory)
        configuration.urlCache = files
        // Every version of an image has its own URL, so a stored copy never goes stale.
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: configuration)
        decoded.totalCostLimit = 100_000_000
    }

    /// How much room the files take up.
    public var storedBytes: Int { files.currentDiskUsage }

    public func clear() {
        files.removeAllCachedResponses()
        decoded.removeAllObjects()
    }

    /// The image if it is ready to show at once.
    public func cachedImage(at url: URL) -> UIImage? {
        decoded.object(forKey: url as NSURL)
    }

    /// Nil if the image cannot be loaded.
    /// - Parameter file: The same image on the device, which goes first. It is shrunk to the size in pixels.
    public func image(at url: URL, or file: (url: URL, pixels: Int)? = nil) async -> UIImage? {
        if let image = cachedImage(at: url) { return image }
        if let file, let image = await Self.image(in: file.url, pixels: file.pixels) {
            remember(image, for: url)
            return image
        }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = await Self.decode(data)
        else { return nil }
        remember(image, for: url)
        return image
    }

    private func remember(_ image: UIImage, for url: URL) {
        let pixels = image.size.width * image.size.height * image.scale * image.scale
        decoded.setObject(image, forKey: url as NSURL, cost: Int(pixels) * 4)
    }

    @concurrent private static func image(in file: URL, pixels: Int) async -> UIImage? {
        guard let image = UIImage(contentsOfFile: file.path) else { return nil }
        let shrink = max(image.size.width, image.size.height) / CGFloat(pixels)
        guard shrink > 1 else { return await image.byPreparingForDisplay() }
        return await image.byPreparingThumbnail(
            ofSize: CGSize(width: image.size.width / shrink, height: image.size.height / shrink)
        )
    }

    /// Shrinks very large images, such as a profile picture straight from a camera.
    private static func decode(_ data: Data) async -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let excess = max(image.size.width, image.size.height) / 1200
        guard excess > 1 else { return await image.byPreparingForDisplay() }
        return await image.byPreparingThumbnail(
            ofSize: CGSize(width: image.size.width / excess, height: image.size.height / excess)
        )
    }
}
#endif
