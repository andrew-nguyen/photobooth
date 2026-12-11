import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Files for imported backdrops: JPEGs plus a JSON index, in Application Support/Backdrops.
struct CustomBackdropStore: Sendable {
    let directory: URL

    init(directory: URL) {
        self.directory = directory
    }

    /// The default folder inside Application Support.
    static func defaultDirectory() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(Constants.Backdrops.customDirectoryName, isDirectory: true)
    }

    func fileURL(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    private var indexURL: URL { directory.appendingPathComponent(Constants.Backdrops.customIndexFileName) }

    /// Custom backdrops whose files still exist. A missing or unreadable index yields `[]` (logged).
    func loadIndex() -> [Backdrop] {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        do {
            let all = try JSONDecoder().decode([Backdrop].self, from: Data(contentsOf: indexURL))
            return all.filter { backdrop in
                guard case .imported(let file) = backdrop.source else { return false }
                return FileManager.default.fileExists(atPath: fileURL(for: file).path)
            }
        } catch {
            AppLog.backdrops.error("Custom backdrop index unreadable: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Downscales `imageData` to a JPEG and records it. Returns the new backdrop.
    func add(imageData: Data, name: String, existing: [Backdrop]) throws -> Backdrop {
        try Self.validateImportSize(byteCount: imageData.count)
        guard let jpeg = Self.downscaledJPEG(from: imageData) else { throw BackdropLibraryError.unreadableImage }
        let id = "custom-\(UUID().uuidString.lowercased())"
        let fileName = "\(id).jpg"
        let backdrop = Backdrop(id: id, name: name, category: .custom, source: .imported(fileName: fileName))
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try jpeg.write(to: fileURL(for: fileName), options: .atomic)
            try writeIndex(existing + [backdrop])
        } catch {
            AppLog.backdrops.error("Backdrop import failed: \(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: fileURL(for: fileName))   // best-effort cleanup of a partial import
            throw BackdropLibraryError.storageFailed
        }
        return backdrop
    }

    /// Deletes `backdrop`'s file and rewrites the index as `remaining`.
    func remove(_ backdrop: Backdrop, remaining: [Backdrop]) throws {
        guard case .imported(let file) = backdrop.source else { throw BackdropLibraryError.notDeletable }
        do {
            try writeIndex(remaining)
            if FileManager.default.fileExists(atPath: fileURL(for: file).path) {
                try FileManager.default.removeItem(at: fileURL(for: file))
            }
        } catch {
            AppLog.backdrops.error("Backdrop delete failed: \(error.localizedDescription, privacy: .public)")
            throw BackdropLibraryError.storageFailed
        }
    }

    private func writeIndex(_ backdrops: [Backdrop]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(backdrops).write(to: indexURL, options: .atomic)
    }

    /// Refuses picked data over `maxBytes` before anything tries to decode it.
    static func validateImportSize(byteCount: Int, maxBytes: Int = Constants.Backdrops.importMaxDataBytes) throws {
        guard byteCount <= maxBytes else {
            AppLog.backdrops.error("Import refused: \(byteCount, privacy: .public) bytes is over the limit")
            throw BackdropLibraryError.imageTooLarge
        }
    }

    /// Decodes any ImageIO-readable data (refusing anything over the import size limit), applies its EXIF orientation, limits the long side
    /// to `maxPixelSize`, and re-encodes as JPEG.
    static func downscaledJPEG(
        from data: Data,
        maxPixelSize: Int = Constants.Backdrops.importMaxPixelSize,
        quality: CGFloat = Constants.Backdrops.importJPEGQuality
    ) -> Data? {
        guard (try? validateImportSize(byteCount: data.count)) != nil,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: quality)
    }
}
