import CoreImage
import Foundation
import Observation
import UIKit

/// All strip backgrounds ("backdrops") the admin can choose: bundled art from `backdrops.json`
/// plus photos imported from Photos. The chosen one fills the whole strip behind the photos. If no bundled art is available, a built-in gradient is offered
/// instead, so there is always at least one backdrop.
@MainActor
protocol BackdropLibrary: AnyObject {
    /// Bundled (or the fallback gradient) first, then custom imports, newest last.
    var backdrops: [Backdrop] { get }
    /// The backdrop to use when none is chosen or the chosen one is gone.
    var defaultBackdrop: Backdrop { get }

    /// Backdrops shown under a filter chip.
    func backdrops(matching filter: BackdropFilter) -> [Backdrop]
    /// Lookup by id.
    func backdrop(id: String) -> Backdrop?
    /// Re-reads the manifest and the custom index.
    func reload()
    /// Imports image data (e.g. from `PhotosPicker`), stores it as a JPEG of at most 2048 px on
    /// its long side, and returns the new custom backdrop.
    func importImage(data: Data, name: String?) throws -> Backdrop
    /// Deletes an imported backdrop and its file. Bundled ones cannot be deleted.
    func deleteCustom(id: String) throws
    /// Full-size image for display. `nil` if the id is unknown or its file is unreadable.
    func uiImage(for id: String) -> UIImage?
    /// Full-size image for compositing. `nil` if the id is unknown or its file is unreadable.
    func ciImage(for id: String) -> CIImage?
    /// The image file on disk, for off-main thumbnail decoding. `nil` for the built-in gradient or an unknown id.
    func imageURL(for id: String) -> URL?
}

enum BackdropLibraryError: Error, Equatable, UserFacingError {
    case unreadableImage
    case imageTooLarge
    case notDeletable
    case notFound
    case storageFailed

    var userMessage: String {
        switch self {
        case .unreadableImage: "That photo could not be used as a strip background. Try a different one."
        case .imageTooLarge:
            "That photo is too large to use (over \(Constants.Backdrops.importMaxDataBytes / (1024 * 1024)) MB). Choose a smaller one."
        case .notDeletable: "Built-in backgrounds cannot be deleted."
        case .notFound: "That background no longer exists."
        case .storageFailed: "The background could not be saved on this iPad. Check free space and try again."
        }
    }
}

/// The app's `BackdropLibrary`: bundle resources + `CustomBackdropStore` on disk.
@MainActor
@Observable
final class DefaultBackdropLibrary: BackdropLibrary {
    private(set) var backdrops: [Backdrop] = []

    @ObservationIgnored private let resources: BackdropResourceLocator
    @ObservationIgnored private let customStore: CustomBackdropStore
    @ObservationIgnored private let cache = NSCache<NSString, CIImage>()

    init(resources: BackdropResourceLocator = BundleBackdropResources(), customStore: CustomBackdropStore) {
        self.resources = resources
        self.customStore = customStore
        reload()
    }

    var defaultBackdrop: Backdrop { backdrops.first ?? .builtInFallback }

    func backdrops(matching filter: BackdropFilter) -> [Backdrop] {
        backdrops.filter(filter.matches)
    }

    func backdrop(id: String) -> Backdrop? {
        backdrops.first { $0.id == id }
    }

    func reload() {
        let bundled = loadBundled()
        let custom = customStore.loadIndex()
        backdrops = (bundled.isEmpty ? [.builtInFallback] : bundled) + custom
        cache.removeAllObjects()
    }

    func importImage(data: Data, name: String?) throws -> Backdrop {
        let customCount = backdrops.filter(\.isDeletable).count
        let trimmedName = name?.trimmed ?? ""
        let title = trimmedName.isEmpty ? "\(Constants.Backdrops.customNamePrefix) \(customCount + 1)" : trimmedName
        let backdrop = try customStore.add(imageData: data, name: title, existing: backdrops.filter(\.isDeletable))
        backdrops = backdrops + [backdrop]
        return backdrop
    }

    func deleteCustom(id: String) throws {
        guard let backdrop = backdrop(id: id) else { throw BackdropLibraryError.notFound }
        guard backdrop.isDeletable else { throw BackdropLibraryError.notDeletable }
        let remaining = backdrops.filter { $0.isDeletable && $0.id != id }
        try customStore.remove(backdrop, remaining: remaining)
        backdrops = backdrops.filter { $0.id != id }
        cache.removeObject(forKey: id as NSString)
    }

    func uiImage(for id: String) -> UIImage? {
        guard let backdrop = backdrop(id: id) else { return nil }
        switch backdrop.source {
        case .bundled(let file): return resources.url(forFile: file).flatMap { UIImage(contentsOfFile: $0.path) }
        case .imported(let file): return UIImage(contentsOfFile: customStore.fileURL(for: file).path)
        case .builtInGradient: return GradientBackdrop.uiImage()
        }
    }

    func imageURL(for id: String) -> URL? {
        guard let backdrop = backdrop(id: id) else { return nil }
        switch backdrop.source {
        case .bundled(let file): return resources.url(forFile: file)
        case .imported(let file): return customStore.fileURL(for: file)
        case .builtInGradient: return nil
        }
    }

    func ciImage(for id: String) -> CIImage? {
        if let cached = cache.object(forKey: id as NSString) { return cached }
        guard let backdrop = backdrop(id: id) else { return nil }
        let image: CIImage?
        switch backdrop.source {
        case .bundled(let file): image = resources.url(forFile: file).flatMap { CIImage(contentsOf: $0) }
        case .imported(let file): image = CIImage(contentsOf: customStore.fileURL(for: file))
        case .builtInGradient: image = GradientBackdrop.ciImage()
        }
        guard let image else {
            AppLog.backdrops.error("Backdrop image unreadable: \(id, privacy: .public)")
            return nil
        }
        cache.setObject(image, forKey: id as NSString)
        return image
    }

    private func loadBundled() -> [Backdrop] {
        guard let data = resources.manifestData() else {
            AppLog.backdrops.notice("No backdrops.json in bundle; using built-in gradient")
            return []
        }
        do {
            return try BackdropManifest.parse(data) { resources.url(forFile: $0) != nil }
        } catch {
            return []   // Already logged by the parser; the fallback gradient is used.
        }
    }
}

/// The built-in plain gradient backdrop (3:4 portrait, 1536×2048).
enum GradientBackdrop {
    static var extent: CGRect {
        CGRect(x: 0, y: 0, width: Constants.Backdrops.canvasWidth, height: Constants.Backdrops.canvasHeight)
    }

    static func ciImage() -> CIImage {
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: extent.height),
            "inputPoint1": CIVector(x: 0, y: 0),
            "inputColor0": CIColor(red: 0.42, green: 0.62, blue: 0.86),
            "inputColor1": CIColor(red: 0.93, green: 0.80, blue: 0.88),
        ])?.outputImage ?? CIImage(color: CIColor(red: 0.6, green: 0.7, blue: 0.85))
        return gradient.cropped(to: extent)
    }

    static func uiImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: extent.size, format: format).image { context in
            let colors = [UIColor(red: 0.42, green: 0.62, blue: 0.86, alpha: 1).cgColor,
                          UIColor(red: 0.93, green: 0.80, blue: 0.88, alpha: 1).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil)
            else { return }
            context.cgContext.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: 0, y: extent.height), options: [])
        }
    }
}
