import Foundation

/// What `SetupModel` needs from the outside world. Build with `live(_:)`; tests pass fakes and closures.
@MainActor
struct SetupDependencies {
    var sessionStore: any SessionStore
    var backdropLibrary: any BackdropLibrary
    /// Camera permission without prompting.
    var cameraPermission: () async -> CameraPermission
    /// Prompts for camera access if undetermined.
    var requestCameraPermission: () async -> CameraPermission
    /// Photos access without prompting.
    var photosAccess: () async -> PhotoLibraryAccess
    /// Prompts for Photos access if undetermined.
    var requestPhotosAccess: () async -> PhotoLibraryAccess
    /// "Today" for new sessions.
    var now: () -> Date = Date.init

    static func live(_ services: AppServices) -> SetupDependencies {
        let source = services.frameSource
        let saver = services.photoSaver
        return SetupDependencies(
            sessionStore: services.sessionStore,
            backdropLibrary: services.backdropLibrary,
            cameraPermission: { await source.permission() },
            requestCameraPermission: { await source.requestPermission() },
            photosAccess: { saver.access() },
            requestPhotosAccess: { await saver.requestAccess() }
        )
    }
}

/// A form field that can show an inline error.
enum SetupField: Hashable, CaseIterable {
    case eventName
    case albumName
    case backdrop
}

/// A missing permission, explained plainly on the Start Session sheet.
enum PermissionProblem: Equatable, Identifiable {
    case camera(CameraPermission)
    case photos(PhotoLibraryAccess)

    var id: String {
        switch self {
        case .camera: "camera"
        case .photos: "photos"
        }
    }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .photos: "Photos"
        }
    }

    var systemImage: String {
        switch self {
        case .camera: "camera.fill"
        case .photos: "photo.on.rectangle"
        }
    }

    /// What is wrong and how to fix it.
    var explanation: String {
        switch self {
        case .camera(let permission):
            permission.userMessage ?? "The camera can't be used."
        case .photos(let access):
            (access.userMessage ?? "Photos can't be saved.")
                + " Without it, guests' photos won't be saved to the event album."
        }
    }

    /// Whether Settings can fix it (denied), as opposed to restrictions or missing hardware.
    var isFixableInSettings: Bool {
        switch self {
        case .camera(let permission): permission == .denied || permission == .notDetermined
        case .photos(let access): access == .denied || access == .notDetermined
        }
    }
}

/// What happened when the admin tapped Start Session (or Save).
enum StartOutcome: Equatable {
    /// Inline errors are showing; focus the first field.
    case invalid(firstField: SetupField)
    /// Permissions are missing; `SetupModel.permissionProblems` lists them.
    case needsPermissions
    /// Saved as the current session. `isNewSession` is false when an already running session was edited.
    case saved(SessionConfig, isNewSession: Bool)
    /// Saving failed; `SetupModel.errorMessage` says why.
    case failed
}
