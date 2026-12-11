import Foundation
import Testing
@testable import Photobooth

/// Records permission prompts and returns scripted answers.
@MainActor
final class PermissionScript {
    var camera: CameraPermission = .authorized
    var cameraAfterRequest: CameraPermission = .authorized
    var photos: PhotoLibraryAccess = .authorized
    var photosAfterRequest: PhotoLibraryAccess = .authorized
    var cameraRequests = 0
    var photosRequests = 0
}

@MainActor
struct AdminSetupModelTests {
    let resourceDir = makeTemporaryDirectory()
    let customDir = makeTemporaryDirectory()
    let today = Date(timeIntervalSince1970: 1_800_000_000)
    let permissions = PermissionScript()

    private func makeLibrary() throws -> DefaultBackdropLibrary {
        let json = """
        [{ "id": "snow", "name": "Snow", "category": "holidays", "file": "snow.jpg" },
         { "id": "cake", "name": "Cake", "category": "birthday", "file": "cake.jpg" },
         { "id": "roses", "name": "Roses", "category": "anniversary", "file": "roses.jpg" }]
        """
        try FileManager.default.createDirectory(at: resourceDir, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: resourceDir.appendingPathComponent("backdrops.json"))
        for file in ["snow.jpg", "cake.jpg", "roses.jpg"] {
            try ImageTestSupport.jpeg(size: CGSize(width: 30, height: 40)).write(to: resourceDir.appendingPathComponent(file))
        }
        return DefaultBackdropLibrary(resources: DirectoryBackdropResources(directory: resourceDir),
                                      customStore: CustomBackdropStore(directory: customDir))
    }

    private func makeModel(store: (any SessionStore)? = nil, editing: SessionConfig? = nil,
                           library: DefaultBackdropLibrary? = nil) throws -> SetupModel {
        let script = permissions
        let dependencies = SetupDependencies(
            sessionStore: store ?? InMemorySessionStore(),
            backdropLibrary: try library ?? makeLibrary(),
            cameraPermission: { script.camera },
            requestCameraPermission: { script.cameraRequests += 1; script.camera = script.cameraAfterRequest; return script.camera },
            photosAccess: { script.photos },
            requestPhotosAccess: { script.photosRequests += 1; script.photos = script.photosAfterRequest; return script.photos },
            now: { [today] in today })
        return SetupModel(dependencies: dependencies, editing: editing)
    }

    // MARK: Defaults

    @Test func newSessionDefaults() throws {
        let model = try makeModel()
        #expect(model.eventName.isEmpty)
        #expect(model.eventDate == today)
        #expect(model.photoCount == Constants.Session.defaultPhotoCount)
        #expect(model.countdownSeconds == Constants.Session.defaultCountdownSeconds)
        #expect(model.backdropID == "snow")
        #expect(!model.isEditingRunningSession)
        #expect(model.error(for: .eventName) == nil)   // No errors until Start is tapped.
    }

    // MARK: Album mirroring

    @Test func albumMirrorsEventNameUntilEdited() throws {
        let model = try makeModel()
        model.setEventName("Gala")
        #expect(model.albumName == "Gala")
        model.setAlbumName("Gala Photos")
        #expect(model.isAlbumNameCustom)
        model.setEventName("Winter Gala")
        #expect(model.albumName == "Gala Photos")
    }

    @Test func clearingAlbumOrUsingEventNameResumesMirroring() throws {
        let model = try makeModel()
        model.setEventName("Gala")
        model.setAlbumName("Custom")
        model.setAlbumName("")
        #expect(!model.isAlbumNameCustom)
        #expect(model.albumName == "Gala")
        model.setAlbumName("Custom")
        model.resetAlbumName()
        model.setEventName("Ball")
        #expect(model.albumName == "Ball")
    }

    @Test func stepperValuesAreClamped() throws {
        let model = try makeModel()
        model.setPhotoCount(9)
        #expect(model.photoCount == 6)
        model.setPhotoCount(0)
        #expect(model.photoCount == 1)
        model.setCountdownSeconds(11)
        #expect(model.countdownSeconds == 10)
        model.setCountdownSeconds(0)
        #expect(model.countdownSeconds == 1)
    }

    // MARK: Validation

    @Test func startWithEmptyNameShowsInlineErrors() async throws {
        let model = try makeModel()
        #expect(await model.start() == .invalid(firstField: .eventName))
        #expect(model.error(for: .eventName) != nil)
        #expect(model.error(for: .albumName) != nil)
        #expect(model.visibleErrorCount == 2)
        model.setEventName("Gala")   // Errors update live after the first attempt.
        #expect(model.visibleErrorCount == 0)
        #expect(permissions.cameraRequests == 0)
    }

    @Test func customAlbumCanBeTheOnlyProblem() async throws {
        let model = try makeModel()
        model.setEventName("Gala")
        model.setAlbumName("Album")
        model.setAlbumName("   ")
        // Whitespace resumes mirroring, so the album is valid again.
        #expect(await model.start() != .invalid(firstField: .albumName))
    }

    // MARK: Start

    @Test func startSavesNewSessionAsCurrent() async throws {
        let store = InMemorySessionStore()
        let model = try makeModel(store: store)
        model.setEventName("  Gala  ")
        model.toggleBackdrop(id: "cake")
        model.toggleBackdrop(id: "snow")
        model.setPhotoCount(4)
        let outcome = await model.start()
        guard case .saved(let session, let isNew) = outcome else { Issue.record("Not saved: \(outcome)"); return }
        #expect(isNew)
        #expect(session.eventName == "Gala")
        #expect(session.albumName == "Gala")
        #expect(session.backdropID == "cake")
        #expect(session.photoCount == 4)
        #expect(store.current == session)
    }

    @Test func undeterminedPermissionsAreRequested() async throws {
        permissions.camera = .notDetermined
        permissions.photos = .notDetermined
        let model = try makeModel()
        model.setEventName("Gala")
        guard case .saved = await model.start() else { Issue.record("Not saved"); return }
        #expect(permissions.cameraRequests == 1)
        #expect(permissions.photosRequests == 1)
    }

    @Test func missingPermissionsBlockStartAndAreExplained() async throws {
        permissions.camera = .denied
        permissions.photos = .notDetermined
        permissions.photosAfterRequest = .denied
        let store = InMemorySessionStore()
        let model = try makeModel(store: store)
        model.setEventName("Gala")
        #expect(await model.start() == .needsPermissions)
        #expect(model.permissionProblems == [.camera(.denied), .photos(.denied)])
        #expect(permissions.cameraRequests == 0)   // Denied is not re-prompted.
        #expect(store.current == nil)
        #expect(model.permissionProblems.allSatisfy { $0.isFixableInSettings })
    }

    @Test func canStartWithoutPhotosWhenCameraWorks() async throws {
        permissions.photos = .denied
        let model = try makeModel()
        model.setEventName("Gala")
        #expect(await model.start() == .needsPermissions)
        guard case .saved = await model.start(ignoringPhotosAccess: true) else { Issue.record("Not saved"); return }
    }

    @Test func editingKeepsIdentityAndIsNotNew() async throws {
        let running = SessionConfig(eventName: "Gala", eventDate: Date(timeIntervalSince1970: 5),
                                    albumName: "Gala Album", photoCount: 2, backdropID: "roses")
        let store = InMemorySessionStore(current: running, recents: [running])
        let model = try makeModel(store: store, editing: running)
        #expect(model.isEditingRunningSession)
        #expect(model.eventDate == running.eventDate)
        #expect(model.isAlbumNameCustom)
        #expect(model.backdropID == "roses")
        model.setPhotoCount(5)
        guard case .saved(let saved, let isNew) = await model.start() else { Issue.record("Not saved"); return }
        #expect(!isNew)
        #expect(saved.id == running.id)
        #expect(saved.createdAt == running.createdAt)
        #expect(store.recents.count == 1)
    }

    @Test func saveFailureSetsMessage() async throws {
        let model = try makeModel(store: FailingSessionStore())
        model.setEventName("Gala")
        #expect(await model.start() == .failed)
        #expect(model.errorMessage == SessionStoreError.writeFailed(underlying: CocoaError(.fileWriteUnknown)).userMessage)
    }

    // MARK: Recent sessions

    @Test func loadingRecentGivesCopyWithTodaysDate() throws {
        let past = SessionConfig(eventName: "Prom", eventDate: Date(timeIntervalSince1970: 0), albumName: "Prom 2025",
                                 photoCount: 6, countdownSeconds: 8, backdropID: "cake")
        let store = InMemorySessionStore(recents: [past], now: { [today] in today })
        let model = try makeModel(store: store)
        #expect(model.recentSessions == [past])
        model.loadRecent(past)
        #expect(model.eventName == "Prom")
        #expect(model.albumName == "Prom 2025")
        #expect(model.isAlbumNameCustom)
        #expect(model.eventDate == today)
        #expect(model.photoCount == 6)
        #expect(model.countdownSeconds == 8)
        #expect(model.backdropID == "cake")
        #expect(model.draft.id != past.id)
        #expect(model.notice == nil)
    }

    @Test func loadingRecentWithMissingBackdropFallsBack() throws {
        let past = SessionConfig(eventName: "Prom", albumName: "Prom", backdropID: "custom-gone")
        let model = try makeModel(store: InMemorySessionStore(recents: [past]))
        model.loadRecent(past)
        #expect(model.backdropID == "snow")
        #expect(model.notice != nil)
        #expect(!model.isAlbumNameCustom)
    }

    // MARK: Backdrops

    @Test func filteringBackdrops() throws {
        let model = try makeModel()
        #expect(model.backdrops.map(\.id) == ["snow", "cake", "roses"])
        model.filter = .birthday
        #expect(model.backdrops.map(\.id) == ["cake"])
        model.filter = .anniversary
        #expect(model.backdrops.map(\.id) == ["roses"])
        model.filter = .mine
        #expect(model.backdrops.isEmpty)
    }

    @Test func importSelectsAndShowsMine() throws {
        let model = try makeModel()
        model.filter = .holidays
        model.importBackdrop(jpegData: ImageTestSupport.jpeg(size: CGSize(width: 60, height: 80)))
        #expect(model.filter == .mine)
        #expect(model.backdrops.count == 1)
        #expect(model.backdropIDs.count == 2)
        #expect(model.backdropIDs.first == "snow", "the default stays first")
        #expect(model.backdrops.first?.id == model.backdropIDs.last)
    }

    @Test func importOfBadDataShowsError() throws {
        let model = try makeModel()
        model.importBackdrop(jpegData: Data("nope".utf8))
        #expect(model.errorMessage == BackdropLibraryError.unreadableImage.userMessage)
        #expect(model.backdropID == "snow")
    }

    @Test func deletingSelectedCustomBackdropSelectsDefault() throws {
        let model = try makeModel()
        model.filter = .mine
        model.importBackdrop(jpegData: ImageTestSupport.jpeg(size: CGSize(width: 60, height: 80)))
        #expect(model.backdrops.count == 1)
        let id = try #require(model.backdropIDs.last)
        model.toggleBackdrop(id: "snow")
        #expect(model.backdropIDs == [id])
        model.deleteBackdrop(id: id)
        #expect(model.backdropIDs == ["snow"], "an emptied set falls back to the default")
        #expect(model.backdrops.isEmpty)
        model.deleteBackdrop(id: "snow")
        #expect(model.errorMessage == BackdropLibraryError.notDeletable.userMessage)
    }

    @Test func selectingUnknownBackdropIsIgnored() throws {
        let model = try makeModel()
        model.toggleBackdrop(id: "ghost")
        #expect(model.backdropID == "snow")
    }

    // MARK: Background set, font, multi-line title

    @Test func tappingTilesBuildsAnOrderedSetAndTheFirstIsTheDefault() throws {
        let model = try makeModel()
        #expect(model.backdropIDs == ["snow"])
        model.toggleBackdrop(id: "roses")
        model.toggleBackdrop(id: "cake")
        #expect(model.backdropIDs == ["snow", "roses", "cake"])
        #expect(model.selectionNumber(for: "roses") == 2)
        model.toggleBackdrop(id: "snow")
        #expect(model.backdropIDs == ["roses", "cake"])
        #expect(model.backdropID == "roses")
        #expect(model.selectionNumber(for: "snow") == nil)
    }

    @Test func theLastBackgroundCannotBeRemoved() throws {
        let model = try makeModel()
        model.toggleBackdrop(id: "snow")
        #expect(model.backdropIDs == ["snow"])
        #expect(model.notice != nil)
    }

    @Test func startSavesTheSetTheFontAndTheTitleLines() async throws {
        let model = try makeModel()
        model.setEventName("Maya's 30th\n\nBirthday Bash ")
        model.toggleBackdrop(id: "cake")
        model.captionFont = .futura
        #expect(model.albumName == "Maya's 30th Birthday Bash", "the album follows the title on one line")
        guard case .saved(let session, _) = await model.start() else { Issue.record("not saved"); return }
        #expect(session.backdropIDs == ["snow", "cake"])
        #expect(session.captionFont == .futura)
        #expect(session.eventName == "Maya's 30th\nBirthday Bash")
        #expect(session.albumName == "Maya's 30th Birthday Bash")
    }

    @Test func editingARunningSessionRestoresSetFontAndMirroredAlbum() throws {
        let running = SessionConfig(eventName: "A\nB", albumName: "A B", backdropIDs: ["cake", "gone", "snow"], captionFont: .didot)
        let model = try makeModel(editing: running)
        #expect(model.backdropIDs == ["cake", "snow"], "backgrounds no longer on the iPad are left out")
        #expect(model.captionFont == .didot)
        #expect(!model.isAlbumNameCustom)
    }

    @Test func loadingARecentSessionSaysWhenSomeBackgroundsAreGone() throws {
        let model = try makeModel()
        model.loadRecent(SessionConfig(eventName: "Prom", albumName: "Prom", backdropIDs: ["cake", "gone"]))
        #expect(model.backdropIDs == ["cake"])
        #expect(model.notice?.contains("left out") == true)
    }

    // MARK: End session

    @Test func endSessionClearsCurrent() throws {
        let running = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "snow")
        let store = InMemorySessionStore(current: running, recents: [running])
        let model = try makeModel(store: store, editing: running)
        #expect(model.endSession())
        #expect(store.current == nil)
        #expect(store.recents == [running])
    }
}

/// A session store whose writes always fail.
@MainActor
final class FailingSessionStore: SessionStore {
    var current: SessionConfig?
    var recents: [SessionConfig] = []
    func load() throws {}
    func save(_ session: SessionConfig) throws { throw SessionStoreError.writeFailed(underlying: CocoaError(.fileWriteUnknown)) }
    func endSession() throws { throw SessionStoreError.writeFailed(underlying: CocoaError(.fileWriteUnknown)) }
    func eraseAll() throws { throw SessionStoreError.writeFailed(underlying: CocoaError(.fileWriteUnknown)) }
    func copyOfRecent(_ session: SessionConfig) -> SessionConfig { session.duplicatedForNewSession() }
}

/// Strip preview inputs and rendering.
struct AdminStripPreviewTests {
    @Test func placeholderNameWhenEventNameEmpty() {
        let input = StripPreviewInput(eventName: "  ", date: .now, photoCount: 3, backdropID: "x")
        #expect(input.displayedEventName == Constants.Setup.placeholderEventName)
        let named = StripPreviewInput(eventName: " Gala ", date: .now, photoCount: 3, backdropID: "x")
        #expect(named.displayedEventName == "Gala")
    }

    @Test func rendersRealLayoutDownscaled() throws {
        let input = StripPreviewInput(eventName: "Gala", date: .now, photoCount: 3, backdropID: "x")
        let image = try #require(StripPreviewRenderer.render(input, background: nil, composer: StripComposer()))
        let layout = StripLayout(frameCount: 3)
        let expectedRatio = layout.canvasSize.width / layout.canvasSize.height
        let pixels = try #require(image.cgImage)
        #expect(abs(CGFloat(pixels.width) / CGFloat(pixels.height) - expectedRatio) < 0.01)
        #expect(CGFloat(max(pixels.width, pixels.height)) <= Constants.Setup.stripPreviewMaxPixelSize + 1)
        #expect(pixels.height > 1000, "sharp enough for the Setup band")
    }

    @Test func fullScreenRenderIsSharperWithTheSameLayout() throws {
        let input = StripPreviewInput(eventName: "Gala\nNight", date: .now, photoCount: 3, backdropID: "x")
        let band = try #require(StripPreviewRenderer.render(input, background: nil, composer: StripComposer())?.cgImage)
        let zoom = try #require(StripPreviewRenderer.render(
            input, background: nil, composer: StripComposer(), maxPixelSize: Constants.Setup.stripZoomMaxPixelSize)?.cgImage)
        #expect(zoom.height > band.height * 3 / 2)
        #expect(CGFloat(zoom.height) <= Constants.Setup.stripZoomMaxPixelSize + 1)
        #expect(abs(CGFloat(zoom.width) / CGFloat(zoom.height) - CGFloat(band.width) / CGFloat(band.height)) < 0.01)
    }

    @Test func placeholderFrameIsThreeByFour() {
        let frame = StripPreviewRenderer.placeholderFrame()
        #expect(abs(frame.size.width / frame.size.height - Constants.Compositing.photoAspectRatio) < 0.01)
    }
}
