import Photos
import UIKit

/// Photos access as the UI needs to explain it.
enum PhotoLibraryAccess: Equatable, Sendable {
    case notDetermined
    case authorized
    /// Limited access: saving works, but the admin should allow full access for the album.
    case limited
    case denied
    case restricted

    var canSave: Bool { self == .authorized || self == .limited }

    var userMessage: String? {
        switch self {
        case .authorized, .limited: nil
        case .notDetermined: "Photobooth needs permission to save photos to your library."
        case .denied: "Photos access is turned off. Open Settings and allow Photobooth full access to Photos."
        case .restricted: "Photos access is restricted on this iPad (Screen Time or device management)."
        }
    }
}

enum PhotoLibrarySaverError: Error, UserFacingError {
    case accessDenied(PhotoLibraryAccess)
    case saveFailed(underlying: Error)

    var userMessage: String {
        switch self {
        case .accessDenied(let access): access.userMessage ?? "Photos could not be saved."
        case .saveFailed: "Photos could not be saved to the album. They are still on screen."
        }
    }
}

/// Saves each guest set to the session album in Photos.
protocol PhotoLibrarySaver: AnyObject, Sendable {
    /// Current access without prompting.
    func access() -> PhotoLibraryAccess
    /// Prompts for `.readWrite` access if needed (album creation needs it) and returns the result.
    func requestAccess() async -> PhotoLibraryAccess
    /// Adds every photo and then the strip to the album named exactly `albumName`, creating it if needed.
    func save(_ set: CapturedSet, toAlbum albumName: String) async throws
    /// Adds `images` to the album named exactly `albumName`, creating it if needed. Used when the
    /// photos and the strip are saved at different moments.
    func save(images: [UIImage], toAlbum albumName: String) async throws
}

/// `PhotoLibrarySaver` using PhotoKit.
///
/// Saves run one at a time (`SerialOperationQueue`), and the album is looked up and created inside
/// that serial section, with its `localIdentifier` cached afterwards, so two quick saves can never
/// both create a same-name album.
final class PhotosLibrarySaver: PhotoLibrarySaver, @unchecked Sendable {
    private let library: PHPhotoLibrary
    private let queue = SerialOperationQueue()
    /// Album title → `localIdentifier`. Only touched inside `queue`.
    private var albumIDs: [String: String] = [:]

    init(library: PHPhotoLibrary = .shared()) {
        self.library = library
    }

    func access() -> PhotoLibraryAccess {
        Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestAccess() async -> PhotoLibraryAccess {
        Self.map(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    func save(_ set: CapturedSet, toAlbum albumName: String) async throws {
        try await save(images: set.photos + [set.strip], toAlbum: albumName)
    }

    func save(images: [UIImage], toAlbum albumName: String) async throws {
        let access = await requestAccess()
        guard access.canSave else {
            AppLog.photos.error("Save skipped: Photos access \(String(describing: access), privacy: .public)")
            throw PhotoLibrarySaverError.accessDenied(access)
        }
        try await queue.run { [self] in try await self.saveSerially(images, toAlbum: albumName) }
    }

    /// Runs inside `queue` only.
    private func saveSerially(_ images: [UIImage], toAlbum albumName: String) async throws {
        let existingAlbum = album(named: albumName)
        var createdAlbumID: String?
        do {
            try await library.performChanges {
                let albumRequest: PHAssetCollectionChangeRequest?
                if let existingAlbum {
                    albumRequest = PHAssetCollectionChangeRequest(for: existingAlbum)
                } else {
                    let creation = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
                    createdAlbumID = creation.placeholderForCreatedAssetCollection.localIdentifier
                    albumRequest = creation
                }
                let placeholders = images.compactMap {
                    PHAssetChangeRequest.creationRequestForAsset(from: $0).placeholderForCreatedAsset
                }
                albumRequest?.addAssets(placeholders as NSArray)
            }
            if let createdAlbumID { albumIDs[albumName] = createdAlbumID }
            AppLog.photos.info("Saved \(images.count, privacy: .public) images to album")
        } catch {
            AppLog.photos.error("Photos save failed: \(error.localizedDescription, privacy: .public)")
            throw PhotoLibrarySaverError.saveFailed(underlying: error)
        }
    }

    /// The album for `name`: the cached one if it still exists, otherwise the user album whose
    /// title is exactly `name` (which is then cached). Runs inside `queue` only.
    private func album(named name: String) -> PHAssetCollection? {
        if let id = albumIDs[name],
           let cached = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject {
            return cached
        }
        albumIDs[name] = nil
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", name)
        options.fetchLimit = 1
        let found = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
        if let found { albumIDs[name] = found.localIdentifier }
        return found
    }

    private static func map(_ status: PHAuthorizationStatus) -> PhotoLibraryAccess {
        switch status {
        case .authorized: .authorized
        case .limited: .limited
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }
}
