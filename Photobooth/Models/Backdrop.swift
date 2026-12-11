import Foundation

/// A background guests are placed in front of.
struct Backdrop: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let category: BackdropCategory
    let source: BackdropSource
    /// How the image is fitted to the strip.
    var fit: BackdropFit = .fill

    /// Only imported backdrops can be deleted by the admin.
    var isDeletable: Bool {
        if case .imported = source { return true }
        return false
    }

    /// The plain gradient used when no bundled art is available.
    static let builtInFallback = Backdrop(
        id: Constants.Backdrops.fallbackID,
        name: Constants.Backdrops.fallbackName,
        category: .custom,
        source: .builtInGradient
    )
}

extension Backdrop {
    /// Hand-written so backdrops saved before `fit` existed still load (as `.fill`).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            category: try container.decode(BackdropCategory.self, forKey: .category),
            source: try container.decode(BackdropSource.self, forKey: .source),
            fit: try container.decodeIfPresent(BackdropFit.self, forKey: .fit) ?? .fill)
    }
}

/// Where a backdrop's image comes from.
enum BackdropSource: Codable, Hashable, Sendable {
    /// A JPEG shipped in the app bundle (flat resource name, e.g. `backdrop-christmas-snow.jpg`).
    case bundled(fileName: String)
    /// A JPEG imported from Photos, stored in Application Support/Backdrops.
    /// Stored as a file name (not an absolute URL) because the container path changes across installs;
    /// resolve it with `BackdropLibrary.fileURL(for:)`.
    case imported(fileName: String)
    /// Generated at runtime; needs no file.
    case builtInGradient
}

/// One entry of `backdrops.json`.
struct BackdropManifestEntry: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let file: String
    /// `"frame"` for border artwork; omitted (or anything else) means fill.
    var fit: String?
}
