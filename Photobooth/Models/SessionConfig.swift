import Foundation

/// One event's setup: what the guests see and where their photos go.
///
/// A value type: edit a local copy (e.g. through a form binding), then hand the
/// result to `SessionStore.save(_:)`. Call `validated()` before saving.
struct SessionConfig: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: UUID
    var eventName: String
    var eventDate: Date
    var albumName: String
    var photoCount: Int
    var countdownSeconds: Int
    var backdropID: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        eventName: String = "",
        eventDate: Date = Date(),
        albumName: String = "",
        photoCount: Int = Constants.Session.defaultPhotoCount,
        countdownSeconds: Int = Constants.Session.defaultCountdownSeconds,
        backdropID: String = Constants.Backdrops.fallbackID,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.eventName = eventName
        self.eventDate = eventDate
        self.albumName = albumName
        self.photoCount = photoCount
        self.countdownSeconds = countdownSeconds
        self.backdropID = backdropID
        self.createdAt = createdAt
    }

    /// Problems that stop this config from being used. Empty when valid.
    /// Out-of-range counts are not errors; `validated()` clamps them.
    var validationErrors: [SessionConfigValidationError] {
        var errors: [SessionConfigValidationError] = []
        if eventName.trimmed.isEmpty { errors.append(.emptyEventName) }
        if albumName.trimmed.isEmpty { errors.append(.emptyAlbumName) }
        if backdropID.trimmed.isEmpty { errors.append(.missingBackdrop) }
        return errors
    }

    /// Returns a cleaned copy (names trimmed, photo count and countdown clamped
    /// into range), or throws `SessionConfigValidationFailure` listing every problem.
    func validated() throws -> SessionConfig {
        let errors = validationErrors
        guard errors.isEmpty else { throw SessionConfigValidationFailure(errors: errors) }
        var copy = self
        copy.eventName = eventName.trimmed
        copy.albumName = albumName.trimmed
        copy.backdropID = backdropID.trimmed
        copy.photoCount = photoCount.clamped(to: Constants.Session.photoCountRange)
        copy.countdownSeconds = countdownSeconds.clamped(to: Constants.Session.countdownRange)
        return copy
    }

    /// A copy to reuse a past setup: new id, and event date / creation time set to `now`.
    func duplicatedForNewSession(now: Date = Date()) -> SessionConfig {
        var copy = self
        copy.id = UUID()
        copy.eventDate = now
        copy.createdAt = now
        return copy
    }
}

/// One reason a `SessionConfig` cannot be used.
enum SessionConfigValidationError: Error, Equatable, CaseIterable, Sendable, UserFacingError {
    case emptyEventName
    case emptyAlbumName
    case missingBackdrop

    var userMessage: String {
        switch self {
        case .emptyEventName: "Please enter an event name."
        case .emptyAlbumName: "Please enter an album name."
        case .missingBackdrop: "Please choose a strip background."
        }
    }
}

/// Thrown by `SessionConfig.validated()`; lists every problem found.
struct SessionConfigValidationFailure: Error, Equatable, UserFacingError {
    let errors: [SessionConfigValidationError]

    var userMessage: String {
        errors.map(\.userMessage).joined(separator: "\n")
    }
}

extension String {
    /// The string without leading/trailing whitespace and newlines.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Comparable {
    /// The value limited to `range`.
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
