#if os(iOS)
import UIKit

/// Loads artwork, keeping files on disk and recently shown images in memory.
@MainActor
public final class ArtworkLoader {
    private let session: URLSession
    private let decoded = NSCache<NSURL, UIImage>()

    /// `directory` holds the files. The system trims them, oldest first, to stay under the limit.
    public init(directory: URL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = URLCache(
            memoryCapacity: 0, diskCapacity: 300_000_000, directory: directory
        )
        // Every version of an image has its own URL, so a stored copy never goes stale.
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: configuration)
        decoded.totalCostLimit = 100_000_000
    }

    /// The image if it is ready to show at once.
    public func cachedImage(at url: URL) -> UIImage? {
        decoded.object(forKey: url as NSURL)
    }

    /// Nil if the image cannot be loaded.
    public func image(at url: URL) async -> UIImage? {
        if let image = cachedImage(at: url) { return image }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = await UIImage(data: data)?.byPreparingForDisplay()
        else { return nil }
        let pixels = image.size.width * image.size.height * image.scale * image.scale
        decoded.setObject(image, forKey: url as NSURL, cost: Int(pixels) * 4)
        return image
    }
}
#endif
