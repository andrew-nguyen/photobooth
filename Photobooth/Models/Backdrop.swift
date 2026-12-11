import Foundation

/// A background guests are placed in front of.
struct Backdrop: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let category: BackdropCategory
    let source: BackdropSource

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
}
