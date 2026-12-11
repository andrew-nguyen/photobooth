import Foundation
import Observation

/// Form state and logic for the Setup screen: event details with album-name mirroring,
/// counts, backdrop choice and filtering, recent sessions, validation, permission checks, and saving.
@MainActor
@Observable
final class SetupModel {
    // MARK: Form

    /// The strip title as typed; line breaks separate title lines.
    private(set) var eventName = ""
    private(set) var albumName = ""
    /// True once the admin typed an album name that differs from the event name.
    private(set) var isAlbumNameCustom = false
    var eventDate: Date
    private(set) var photoCount = Constants.Session.defaultPhotoCount
    private(set) var countdownSeconds = Constants.Session.defaultCountdownSeconds
    /// The strip backgrounds guests can pick from, in the order the admin tapped them. Never empty.
    private(set) var backdropIDs: [String]
    /// The default background: the first one picked. Shown in the strip preview.
    var backdropID: String { backdropIDs.first ?? dependencies.backdropLibrary.defaultBackdrop.id }
    var captionFont: CaptionFont = .system
    var filter: BackdropFilter = .all

    // MARK: Status

    /// The running session being edited, if the admin re-entered mid-event.
    let editingSession: SessionConfig?
    /// Inline errors appear only after the first Start attempt, then update live.
    private(set) var hasAttemptedStart = false
    private(set) var isStarting = false
    private(set) var permissionProblems: [PermissionProblem] = []
    /// Plain-language problem (saving, importing, deleting). Show as an alert.
    var errorMessage: String?
    /// One-line notice, e.g. a loaded recent session's backdrop no longer exists.
    var notice: String?

    @ObservationIgnored let dependencies: SetupDependencies
    /// Id and creation time of the session being built; kept when editing so the running session is updated in place.
    @ObservationIgnored private var sessionID = UUID()
    @ObservationIgnored private var createdAt: Date

    init(dependencies: SetupDependencies, editing session: SessionConfig? = nil) {
        self.dependencies = dependencies
        self.editingSession = session
        self.eventDate = dependencies.now()
        self.createdAt = dependencies.now()
        self.backdropIDs = [dependencies.backdropLibrary.defaultBackdrop.id]
        if let session { apply(session) }
    }

    var isEditingRunningSession: Bool { editingSession != nil }

    // MARK: Event details

    func setEventName(_ name: String) {
        eventName = name
        if !isAlbumNameCustom { albumName = mirroredAlbumName }
    }

    /// The event name on one line (title line breaks become spaces), which the album name follows.
    var mirroredAlbumName: String { Self.singleLine(eventName) }

    /// A hand edit. Clearing the field (or typing the event name) resumes mirroring.
    func setAlbumName(_ name: String) {
        albumName = name
        isAlbumNameCustom = !(name.trimmed.isEmpty || name == mirroredAlbumName)
        if !isAlbumNameCustom { albumName = mirroredAlbumName }
    }

    /// "Use event name": resume mirroring.
    func resetAlbumName() {
        isAlbumNameCustom = false
        albumName = mirroredAlbumName
    }

    func setPhotoCount(_ count: Int) {
        photoCount = count.clamped(to: Constants.Session.photoCountRange)
    }

    func setCountdownSeconds(_ seconds: Int) {
        countdownSeconds = seconds.clamped(to: Constants.Session.countdownRange)
    }

    // MARK: Backdrops

    var backdrops: [Backdrop] { dependencies.backdropLibrary.backdrops(matching: filter) }
    var selectedBackdrop: Backdrop? { dependencies.backdropLibrary.backdrop(id: backdropID) }

    /// 1-based position of a background in the guests' set, or `nil` if it isn't in it.
    func selectionNumber(for id: String) -> Int? {
        backdropIDs.firstIndex(of: id).map { $0 + 1 }
    }

    /// Tapping a tile: adds the background to the end of the set, or takes it out. The last
    /// remaining background can't be removed, so there is always one for the strip.
    func toggleBackdrop(id: String) {
        guard dependencies.backdropLibrary.backdrop(id: id) != nil else { return }
        if let index = backdropIDs.firstIndex(of: id) {
            guard backdropIDs.count > 1 else {
                notice = "Guests need at least one strip background. Pick another one first to swap it."
                return
            }
            backdropIDs.remove(at: index)
        } else {
            backdropIDs.append(id)
        }
    }

    /// Adds an imported photo (already downscaled off the main thread) to the guests' set.
    func importBackdrop(jpegData: Data) {
        do {
            let backdrop = try dependencies.backdropLibrary.importImage(data: jpegData, name: nil)
            if !filter.matches(backdrop) { filter = .mine }
            backdropIDs.append(backdrop.id)
        } catch {
            AppLog.backdrops.error("Import failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "That photo could not be imported."
        }
    }

    /// Deletes an imported backdrop and takes it out of the set; an emptied set gets the default.
    func deleteBackdrop(id: String) {
        do {
            try dependencies.backdropLibrary.deleteCustom(id: id)
            backdropIDs.removeAll { $0 == id }
            if backdropIDs.isEmpty { backdropIDs = [dependencies.backdropLibrary.defaultBackdrop.id] }
        } catch {
            AppLog.backdrops.error("Delete failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "That background could not be deleted."
        }
    }

    // MARK: Recent sessions

    var recentSessions: [SessionConfig] { dependencies.sessionStore.recents }

    /// Fills the form with a copy of a past setup (new id, today's date).
    func loadRecent(_ session: SessionConfig) {
        let copy = dependencies.sessionStore.copyOfRecent(session)
        apply(copy)
        let missing = session.backdropIDs.filter { dependencies.backdropLibrary.backdrop(id: $0) == nil }
        if missing.count == session.backdropIDs.count {
            notice = "The strip background from “\(session.eventNameSingleLine)” is no longer on this iPad, so the default is selected."
        } else if !missing.isEmpty {
            notice = "Some strip backgrounds from “\(session.eventNameSingleLine)” are no longer on this iPad and were left out."
        } else {
            notice = nil
        }
    }

    // MARK: Validation

    /// The session the form describes (unvalidated).
    var draft: SessionConfig {
        SessionConfig(
            id: sessionID, eventName: eventName, eventDate: eventDate, albumName: albumName,
            photoCount: photoCount, countdownSeconds: countdownSeconds, backdropIDs: backdropIDs,
            captionFont: captionFont,
            createdAt: createdAt)
    }

    /// Current problems per field, regardless of whether they are shown yet.
    var validationErrors: [SetupField: String] {
        var errors: [SetupField: String] = [:]
        for error in draft.validationErrors {
            switch error {
            case .emptyEventName: errors[.eventName] = error.userMessage
            case .emptyAlbumName: errors[.albumName] = error.userMessage
            case .missingBackdrop: errors[.backdrop] = error.userMessage
            }
        }
        if errors[.backdrop] == nil, selectedBackdrop == nil {
            errors[.backdrop] = SessionConfigValidationError.missingBackdrop.userMessage
        }
        return errors
    }

    /// The inline error to show under `field`, if any.
    func error(for field: SetupField) -> String? {
        hasAttemptedStart ? validationErrors[field] : nil
    }

    var visibleErrorCount: Int { hasAttemptedStart ? validationErrors.count : 0 }

    // MARK: Start

    /// Validates, checks permissions (prompting if undetermined), then saves as the current session.
    func start(ignoringPhotosAccess: Bool = false) async -> StartOutcome {
        hasAttemptedStart = true
        let errors = validationErrors
        if let first = SetupField.allCases.first(where: { errors[$0] != nil }) {
            return .invalid(firstField: first)
        }
        isStarting = true
        defer { isStarting = false }
        permissionProblems = await missingPermissions(ignoringPhotos: ignoringPhotosAccess)
        guard permissionProblems.isEmpty else { return .needsPermissions }
        return save()
    }

    /// Clears the permission sheet.
    func dismissPermissionProblems() {
        permissionProblems = []
    }

    private func save() -> StartOutcome {
        do {
            let session = try draft.validated()
            let wasRunning = dependencies.sessionStore.current?.id == session.id
            try dependencies.sessionStore.save(session)
            AppLog.session.info("Session saved (new: \(!wasRunning, privacy: .public))")
            return .saved(session, isNewSession: !wasRunning)
        } catch {
            AppLog.session.error("Session save failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "The session could not be saved. Please try again."
            return .failed
        }
    }

    private func missingPermissions(ignoringPhotos: Bool) async -> [PermissionProblem] {
        var problems: [PermissionProblem] = []
        var camera = await dependencies.cameraPermission()
        if camera == .notDetermined { camera = await dependencies.requestCameraPermission() }
        if !camera.isUsable { problems.append(.camera(camera)) }
        guard !ignoringPhotos else { return problems }
        var photos = await dependencies.photosAccess()
        if photos == .notDetermined { photos = await dependencies.requestPhotosAccess() }
        if !photos.canSave { problems.append(.photos(photos)) }
        return problems
    }

    /// Ends the running session (recents are kept).
    func endSession() -> Bool {
        do {
            try dependencies.sessionStore.endSession()
            AppLog.session.info("Session ended by admin")
            return true
        } catch {
            AppLog.session.error("End session failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = (error as? UserFacingError)?.userMessage ?? "The session could not be ended. Please try again."
            return false
        }
    }

    // MARK: Helpers

    private func apply(_ session: SessionConfig) {
        sessionID = session.id
        createdAt = session.createdAt
        eventName = session.eventName
        eventDate = session.eventDate
        isAlbumNameCustom = !(session.albumName.trimmed.isEmpty || session.albumName == mirroredAlbumName)
        albumName = isAlbumNameCustom ? session.albumName : mirroredAlbumName
        photoCount = session.photoCount.clamped(to: Constants.Session.photoCountRange)
        countdownSeconds = session.countdownSeconds.clamped(to: Constants.Session.countdownRange)
        let available = session.cleanedBackdropIDs.filter { dependencies.backdropLibrary.backdrop(id: $0) != nil }
        backdropIDs = available.isEmpty ? [dependencies.backdropLibrary.defaultBackdrop.id] : available
        captionFont = session.captionFont
        filter = .all
    }

    private static func singleLine(_ name: String) -> String {
        name.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
