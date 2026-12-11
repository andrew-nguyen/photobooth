import Observation
import os
import UIKit

// Fakes for tests and SwiftUI previews. They live in the app target so previews can use them.

/// `SessionStore` kept in memory.
@MainActor
@Observable
final class InMemorySessionStore: SessionStore {
    private(set) var current: SessionConfig?
    private(set) var recents: [SessionConfig]
    @ObservationIgnored private let now: () -> Date

    init(current: SessionConfig? = nil, recents: [SessionConfig] = [], now: @escaping () -> Date = Date.init) {
        self.current = current
        self.recents = recents
        self.now = now
    }

    func load() throws {}

    func save(_ session: SessionConfig) throws {
        let next = SessionStoreSnapshot(current: current, recents: recents)
            .saving(session, limit: Constants.Session.maxRecentSessions)
        current = next.current
        recents = next.recents
    }

    func endSession() throws { current = nil }

    func eraseAll() throws {
        current = nil
        recents = []
    }

    func copyOfRecent(_ session: SessionConfig) -> SessionConfig {
        session.duplicatedForNewSession(now: now())
    }
}

/// `PhotoLibrarySaver` that records saves instead of touching Photos.
final class FakePhotoLibrarySaver: PhotoLibrarySaver, @unchecked Sendable {
    struct SavedSet: Equatable {
        let setID: UUID
        let imageCount: Int
        let albumName: String
    }

    /// A save of loose images (photos first, the strip later).
    struct SavedImages: Equatable {
        let imageCount: Int
        let albumName: String
    }

    private let state = OSAllocatedUnfairLock(initialState: [SavedSet]())
    private let imageState = OSAllocatedUnfairLock(initialState: [SavedImages]())
    let accessResult: PhotoLibraryAccess
    let failure: PhotoLibrarySaverError?

    init(access: PhotoLibraryAccess = .authorized, failure: PhotoLibrarySaverError? = nil) {
        self.accessResult = access
        self.failure = failure
    }

    var saved: [SavedSet] { state.withLock { $0 } }
    var savedImages: [SavedImages] { imageState.withLock { $0 } }

    func access() -> PhotoLibraryAccess { accessResult }
    func requestAccess() async -> PhotoLibraryAccess { accessResult }

    func save(_ set: CapturedSet, toAlbum albumName: String) async throws {
        if let failure { throw failure }
        state.withLock { $0.append(SavedSet(setID: set.id, imageCount: set.photos.count + 1, albumName: albumName)) }
    }
}

extension FakePhotoLibrarySaver {
    func save(images: [UIImage], toAlbum albumName: String) async throws {
        if let failure { throw failure }
        imageState.withLock { $0.append(SavedImages(imageCount: images.count, albumName: albumName)) }
    }
}

/// `ComposeAvailability` with fixed answers.
struct FakeComposeAvailability: ComposeAvailability {
    var canSendMail = true
    var canSendText = true
    var canSendTextAttachments = true
}

/// `PhotoCapturer` that returns solid-colour 3:4 images, or fails on demand.
final class FakePhotoCapturer: PhotoCapturer, @unchecked Sendable {
    private let count = OSAllocatedUnfairLock(initialState: 0)
    let failure: Error?

    init(failure: Error? = nil) {
        self.failure = failure
    }

    var captureCount: Int { count.withLock { $0 } }

    func captureStill() async throws -> UIImage {
        if let failure { throw failure }
        count.withLock { $0 += 1 }
        return Self.solidImage(size: CGSize(width: 30, height: 40), color: .systemTeal)
    }

    static func solidImage(size: CGSize, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

/// `StripComposing` that returns a tiny image without drawing the real layout.
struct FakeStripComposer: StripComposing {
    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, artwork: StripArtwork?, scale: CGFloat) -> UIImage {
        FakePhotoCapturer.solidImage(size: CGSize(width: 10, height: 10 * max(photos.count, 1)), color: .white)
    }
}
