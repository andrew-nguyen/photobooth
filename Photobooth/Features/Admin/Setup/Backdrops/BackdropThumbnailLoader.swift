import ImageIO
import UIKit

/// Downsampled backdrop thumbnails, decoded off the main thread with ImageIO and cached in memory.
/// Never decodes the full-size image: ImageIO reads straight to the thumbnail size.
final class BackdropThumbnailLoader: @unchecked Sendable {
    /// Shared across Setup visits so the grid is instant the second time.
    static let shared = BackdropThumbnailLoader()
    /// Larger decodes for the strip preview's background (the tile thumbnails would look soft there).
    static let stripBackgrounds = BackdropThumbnailLoader(
        maxPixelSize: Int(Constants.Setup.stripPreviewMaxPixelSize), countLimit: Constants.Setup.stripBackgroundCacheCountLimit)

    private let cache = NSCache<NSString, UIImage>()   // NSCache is thread-safe.
    private let maxPixelSize: Int

    init(maxPixelSize: Int = Constants.Setup.thumbnailMaxPixelSize,
         countLimit: Int = Constants.Setup.thumbnailCacheCountLimit) {
        self.maxPixelSize = maxPixelSize
        cache.countLimit = countLimit
    }

    /// Cached thumbnail, if already decoded (lets views show it without a loading flash).
    func cached(id: String) -> UIImage? {
        cache.object(forKey: id as NSString)
    }

    /// The thumbnail for a backdrop whose image lives at `url` (`nil` = the built-in gradient).
    func thumbnail(id: String, url: URL?) async -> UIImage? {
        if let hit = cached(id: id) { return hit }
        let size = maxPixelSize
        let image = await Task.detached(priority: .userInitiated) {
            url.map { Self.downsample($0, maxPixelSize: size) } ?? Self.gradientThumbnail(maxPixelSize: size)
        }.value
        if let image {
            cache.setObject(image, forKey: id as NSString)
        } else {
            AppLog.backdrops.error("Thumbnail failed for \(id, privacy: .public)")
        }
        return image
    }

    /// Forgets a deleted backdrop.
    func evict(id: String) {
        cache.removeObject(forKey: id as NSString)
    }

    static func downsample(_ url: URL, maxPixelSize: Int) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func gradientThumbnail(maxPixelSize: Int) -> UIImage? {
        let full = GradientBackdrop.uiImage()
        let scale = CGFloat(maxPixelSize) / max(full.size.width, full.size.height)
        let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
        return full.preparingThumbnail(of: size)
    }
}
