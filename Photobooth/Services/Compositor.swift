import CoreImage
import Metal
import UIKit

enum CompositorError: Error, UserFacingError {
    case renderFailed

    var userMessage: String { "The photo could not be processed. Please try again." }
}

/// Turns a camera frame into a photo: the centred 3:4 crop, mirrored for the selfie view. Nothing
/// in the picture is replaced. Owns the one shared Metal-backed `CIContext`.
///
/// All methods only build Core Image graphs except `render…`, so they are cheap
/// enough to call per preview frame.
final class Compositor: @unchecked Sendable {
    /// Shared Metal device (nil only if Metal is unavailable).
    let device: MTLDevice?
    /// The one shared context; use it for every render in the app.
    let context: CIContext

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        self.device = device
        let options: [CIContextOption: Any] = [.cacheIntermediates: false, .name: "Photobooth"]
        if let device {
            context = CIContext(mtlDevice: device, options: options)
        } else {
            AppLog.compositing.error("Metal unavailable; Core Image falls back to its default renderer")
            context = CIContext(options: options)
        }
    }

    /// The photo for one frame.
    /// - Parameters:
    ///   - frame: Upright, un-mirrored camera frame (any aspect, any extent origin).
    ///   - mirrored: Flip horizontally for the selfie view. Preview and stills both use `true`.
    /// - Returns: The centred 3:4 portrait crop with extent origin `.zero`.
    func photo(from frame: CIImage, mirrored: Bool = true) -> CIImage {
        let crop = Self.centeredCrop(of: frame.extent, aspectRatio: Constants.Compositing.photoAspectRatio)
        let photo = Self.normalized(frame, cropRect: crop)
        return mirrored ? Self.mirror(photo) : photo
    }

    /// Renders `image` to a `UIImage` (sRGB). Use for stills, not for preview frames.
    func renderUIImage(_ image: CIImage) throws -> UIImage {
        guard let cgImage = context.createCGImage(image, from: image.extent) else {
            AppLog.compositing.error("createCGImage failed for extent \(String(describing: image.extent), privacy: .public)")
            throw CompositorError.renderFailed
        }
        return UIImage(cgImage: cgImage)
    }

    // MARK: - Geometry helpers (static and pure)

    /// The largest rect of `aspectRatio` centred in `extent`, in whole pixels.
    static func centeredCrop(of extent: CGRect, aspectRatio: CGFloat) -> CGRect {
        let width: CGFloat
        let height: CGFloat
        if extent.width / extent.height > aspectRatio {
            height = extent.height
            width = (height * aspectRatio).rounded(.down)
        } else {
            width = extent.width
            height = (width / aspectRatio).rounded(.down)
        }
        return CGRect(
            x: (extent.midX - width / 2).rounded(.down),
            y: (extent.midY - height / 2).rounded(.down),
            width: width,
            height: height
        )
    }

    /// Crops to `cropRect` and moves the result to origin `.zero`.
    static func normalized(_ image: CIImage, cropRect: CGRect) -> CIImage {
        image.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
    }

    /// Stretches `image` to exactly cover `extent`.
    static func scaled(_ image: CIImage, to extent: CGRect) -> CIImage {
        let source = image.extent
        guard source.width > 0, source.height > 0 else { return image }
        let transform = CGAffineTransform(translationX: -source.minX, y: -source.minY)
            .concatenating(CGAffineTransform(scaleX: extent.width / source.width, y: extent.height / source.height))
            .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return image.transformed(by: transform)
    }

    /// Flips horizontally about the centre of its (origin-zero) extent.
    static func mirror(_ image: CIImage) -> CIImage {
        let extent = image.extent
        return image.transformed(by: CGAffineTransform(scaleX: -1, y: 1)
            .concatenating(CGAffineTransform(translationX: extent.minX + extent.maxX, y: 0)))
    }
}
