import Foundation
import Observation

/// The app's dependency container. Build once with `live()` at launch (or `fakes()` for
/// tests and previews) and pass down with `.environment(services)`; read it in views
/// with `@Environment(AppServices.self)`.
@MainActor
@Observable
final class AppServices {
    let sessionStore: any SessionStore
    let pinStore: any PINStore
    let backdropLibrary: any BackdropLibrary
    /// Live camera (or simulated) → 3:4 crop and mirror. Also the `PhotoCapturer`
    /// and the `PreviewImageProvider` for `LivePreviewView`.
    let pipeline: CapturePipeline
    let stripComposer: any StripComposing
    let photoSaver: any PhotoLibrarySaver
    let composeAvailability: any ComposeAvailability
    let contactValidator: ContactValidator
    /// Persists the admin gate's attempts and lockout so a relaunch can't clear them.
    let gateLockoutStore: GateLockoutStore
    /// Plain-language problems found while starting up (e.g. unreadable saved sessions). Show to the admin.
    let startupIssues: [String]

    var frameSource: any FrameSource { pipeline.source }
    var compositor: Compositor { pipeline.compositor }

    init(
        sessionStore: any SessionStore,
        pinStore: any PINStore,
        backdropLibrary: any BackdropLibrary,
        pipeline: CapturePipeline,
        stripComposer: any StripComposing,
        photoSaver: any PhotoLibrarySaver,
        composeAvailability: any ComposeAvailability,
        contactValidator: ContactValidator = ContactValidator(),
        gateLockoutStore: GateLockoutStore = InMemoryGateLockoutStore(),
        startupIssues: [String] = []
    ) {
        self.sessionStore = sessionStore
        self.pinStore = pinStore
        self.backdropLibrary = backdropLibrary
        self.pipeline = pipeline
        self.stripComposer = stripComposer
        self.photoSaver = photoSaver
        self.composeAvailability = composeAvailability
        self.contactValidator = contactValidator
        self.gateLockoutStore = gateLockoutStore
        self.startupIssues = startupIssues
    }

    /// Dependencies for a `GuestFlowModel` backed by these services and the real clock.
    func guestFlowDependencies() -> GuestFlowDependencies {
        GuestFlowDependencies(
            capturer: pipeline,
            stripComposer: stripComposer,
            photoSaver: photoSaver,
            composeAvailability: composeAvailability,
            contactValidator: contactValidator,
            stripBackground: { [backdropLibrary] id in
                backdropLibrary.uiImage(for: id) ?? backdropLibrary.uiImage(for: backdropLibrary.defaultBackdrop.id)
            },
            stripBackgroundFit: { [backdropLibrary] id in
                (backdropLibrary.backdrop(id: id) ?? backdropLibrary.defaultBackdrop).fit
            }
        )
    }

    /// A guest flow for `session`.
    func makeGuestFlowModel(session: SessionConfig) -> GuestFlowModel {
        GuestFlowModel(session: session, dependencies: guestFlowDependencies())
    }
}

extension AppServices {
    /// Production services. Uses the simulated camera in the simulator or when there is no front camera.
    static func live() -> AppServices {
        var issues: [String] = []
        let sessionStore = makeSessionStore(issues: &issues)
        let customStore = makeCustomBackdropStore(issues: &issues)
        let pipeline = CapturePipeline(
            source: makeFrameSource(), compositor: Compositor())
        return AppServices(
            sessionStore: sessionStore,
            pinStore: KeychainPINStore(),
            backdropLibrary: DefaultBackdropLibrary(customStore: customStore),
            pipeline: pipeline,
            stripComposer: StripComposer(),
            photoSaver: PhotosLibrarySaver(),
            composeAvailability: SystemComposeAvailability(),
            gateLockoutStore: UserDefaultsGateLockoutStore(),
            startupIssues: issues
        )
    }

    /// All-fake services for tests and previews: in-memory stores, a simulated camera,
    /// a recording photo saver, and fixed compose availability. Touches no real Photos/Keychain data.
    static func fakes(
        session: SessionConfig? = nil,
        photoSaver: any PhotoLibrarySaver = FakePhotoLibrarySaver(),
        composeAvailability: any ComposeAvailability = FakeComposeAvailability(),
        backdropDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("photobooth-fake-backdrops-\(UUID().uuidString)")
    ) -> AppServices {
        AppServices(
            sessionStore: InMemorySessionStore(current: session, recents: session.map { [$0] } ?? []),
            pinStore: KeychainPINStore(storage: InMemorySecretStorage()),
            backdropLibrary: DefaultBackdropLibrary(
                resources: BundleBackdropResources(), customStore: CustomBackdropStore(directory: backdropDirectory)),
            pipeline: CapturePipeline(source: SimulatedFrameSource(), compositor: Compositor()),
            stripComposer: StripComposer(),
            photoSaver: photoSaver,
            composeAvailability: composeAvailability
        )
    }

    private static func makeFrameSource() -> any FrameSource {
        #if targetEnvironment(simulator)
        return SimulatedFrameSource()
        #else
        if CameraFrameSource.frontCamera == nil {
            AppLog.camera.notice("No front camera; using simulated frames")
            return SimulatedFrameSource()
        }
        return CameraFrameSource()
        #endif
    }

    private static func makeSessionStore(issues: inout [String]) -> any SessionStore {
        do {
            let store = FileSessionStore(directory: try FileSessionStore.defaultDirectory())
            do {
                try store.load()
            } catch {
                issues.append((error as? UserFacingError)?.userMessage ?? "Saved sessions could not be read.")
            }
            return store
        } catch {
            AppLog.session.error("Application Support unavailable: \(error.localizedDescription, privacy: .public)")
            issues.append("Sessions can't be saved on this iPad right now; they will last until the app closes.")
            return InMemorySessionStore()
        }
    }

    private static func makeCustomBackdropStore(issues: inout [String]) -> CustomBackdropStore {
        do {
            return CustomBackdropStore(directory: try CustomBackdropStore.defaultDirectory())
        } catch {
            AppLog.backdrops.error("Backdrop folder unavailable: \(error.localizedDescription, privacy: .public)")
            issues.append("Imported strip backgrounds can't be stored on this iPad right now.")
            return CustomBackdropStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent(Constants.Backdrops.customDirectoryName))
        }
    }
}
