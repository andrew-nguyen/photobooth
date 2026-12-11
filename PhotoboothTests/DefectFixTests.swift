import CoreImage
import Foundation
import os
import Testing
import UIKit
@testable import Photobooth

/// First save waits until released and then succeeds; every later save fails at once.
final class SlowThenFailingSaver: PhotoLibrarySaver, @unchecked Sendable {
    private let calls = OSAllocatedUnfairLock(initialState: 0)
    private let released = OSAllocatedUnfairLock(initialState: false)

    func release() { released.withLock { $0 = true } }
    func access() -> PhotoLibraryAccess { .authorized }
    func requestAccess() async -> PhotoLibraryAccess { .authorized }

    func save(_ set: CapturedSet, toAlbum albumName: String) async throws {
        let call = calls.withLock { $0 += 1; return $0 }
        guard call == 1 else { throw PhotoLibrarySaverError.accessDenied(.denied) }
        while !released.withLock({ $0 }) { await Task.yield() }
    }

    func save(images: [UIImage], toAlbum albumName: String) async throws {}
}

/// Records the background each strip was composed on.
final class RecordingStripComposer: StripComposing, @unchecked Sendable {
    private let backgrounds = OSAllocatedUnfairLock(initialState: [CGSize?]())
    var backgroundSizes: [CGSize?] { backgrounds.withLock { $0 } }

    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, artwork: StripArtwork?, scale: CGFloat) -> UIImage {
        backgrounds.withLock { $0.append(artwork?.image.size) }
        return FakeStripComposer().compose(photos: photos, eventName: eventName, date: date, background: artwork?.image)
    }
}

@MainActor
struct GuestFlowFixTests {
    let harness = FlowHarness()

    private func runToReview(_ model: GuestFlowModel) async {
        model.start()
        await model.flowTask?.value
    }

    @Test func resetClearsTheGuestErrorMessage() async {
        let failing = FlowHarness(capturer: FakePhotoCapturer(failure: CaptureError.noFrameAvailable))
        let model = failing.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        #expect(model.errorMessage != nil)
        model.reset()
        #expect(model.errorMessage == nil)
    }

    @Test func aSlowEarlierSaveCannotHideALaterFailure() async {
        let saver = SlowThenFailingSaver()
        let session = SessionConfig(eventName: "Gala", albumName: "Gala", photoCount: 1, countdownSeconds: 1,
                                    backdropID: "x")
        let scripted = GuestFlowModel(session: session, dependencies: GuestFlowDependencies(
            capturer: FakePhotoCapturer(), stripComposer: FakeStripComposer(), photoSaver: saver,
            composeAvailability: FakeComposeAvailability(), sleep: { _ in await Task.yield() }))
        await runToReview(scripted)
        let firstSave = scripted.saveTask
        #expect(scripted.saveStatus == .saving)
        scripted.retake()
        await scripted.flowTask?.value
        await scripted.saveTask?.value
        guard case .failed = scripted.saveStatus else { Issue.record("second save must fail"); return }
        saver.release()
        await firstSave?.value
        guard case .failed = scripted.saveStatus else { Issue.record("late success must not clear the failure"); return }
        // The failure also stays across turns until the host dismisses it.
        scripted.reset()
        guard case .failed = scripted.saveStatus else { Issue.record("banner must stay until dismissed"); return }
        scripted.dismissSaveBanner()
        #expect(scripted.saveStatus == .idle)
    }

    @Test func resetWhileFinishingStillSavesTheCompletedSet() async {
        let model = harness.makeModel(photos: 2, countdown: 1)
        harness.onSleep = { model in
            if case .captured(2, 2, _) = model.state { model.reset() }
        }
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
        #expect(model.state == .attract)
        #expect(harness.saver.saved.count == 1)
        #expect(harness.saver.saved.first?.imageCount == 3)
    }

    @Test func resetDuringCountdownSavesNothing() async {
        let model = harness.makeModel(photos: 2, countdown: 1)
        harness.onSleep = { model in
            if case .countdown(2, _, _) = model.state { model.reset() }
        }
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
        #expect(harness.saver.saved.isEmpty)
    }

    @Test func zeroPhotoCountStillTakesOnePhoto() async {
        let model = harness.makeModel(photos: 3, countdown: 1)
        var bad = model.session
        bad.photoCount = 0
        bad.countdownSeconds = 0
        model.updateSession(bad)
        await runToReview(model)
        #expect(harness.capturer.captureCount == 1)
        if case .review = model.state {} else { Issue.record("expected review") }
    }

    @Test func startIsBlockedWhileTheCameraIsNotReady() {
        let model = harness.makeModel()
        model.setCameraReady(false)
        model.start()
        #expect(model.state == .attract)
        #expect(model.flowTask == nil)
        model.setCameraReady(true)
        model.start()
        #expect(model.flowTask != nil)   // The countdown has been launched.
        model.reset()
    }

    @Test func numberPadEditsTheTextInputOnly() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.chooseSend()
        for key in [PhonePadKey.plus, .digit(4), .digit(4), .plus, .delete] { model.pressPhoneKey(key) }
        #expect(model.contactInput == "+4")
        model.selectContactKind(.email)
        model.pressPhoneKey(.digit(1))
        #expect(model.contactInput.isEmpty)
    }

    @Test func stripIsComposedOnTheSessionBackground() async {
        let composer = RecordingStripComposer()
        let art = FakePhotoCapturer.solidImage(size: CGSize(width: 12, height: 16), color: .green)
        var requested: [String] = []
        let session = SessionConfig(eventName: "Gala", albumName: "Gala", photoCount: 1, countdownSeconds: 1,
                                    backdropID: "art-1")
        let model = GuestFlowModel(session: session, dependencies: GuestFlowDependencies(
            capturer: FakePhotoCapturer(), stripComposer: composer, photoSaver: FakePhotoLibrarySaver(),
            composeAvailability: FakeComposeAvailability(),
            stripBackground: { requested.append($0); return art },
            sleep: { _ in await Task.yield() }))
        await runToReview(model)
        #expect(requested == ["art-1"])
        #expect(composer.backgroundSizes == [CGSize(width: 12, height: 16)])
        guard case .review(let set) = model.state else { Issue.record("expected review"); return }
        #expect(set.stripJPEG != nil)   // Encoded off the main actor with the strip.
    }
}

struct PhoneEntryTests {
    @Test func keysBuildPlainDigits() {
        var entry = ""
        for key in [PhonePadKey.digit(5), .plus, .digit(5), .digit(12), .delete, .digit(1)] {
            entry = PhoneEntry.applying(key, to: entry)
        }
        #expect(entry == "51")
        #expect(PhoneEntry.applying(.plus, to: "") == "+")
        #expect(PhoneEntry.applying(.delete, to: "") == "")
        #expect(PhoneEntry.applying(.digit(1), to: "123", maxLength: 3) == "123")
    }

    @Test func displayGroupsWithoutChangingCharacters() {
        #expect(PhoneEntry.displayText(for: "5551234567") == "555 123 4567")
        #expect(PhoneEntry.displayText(for: "555") == "555")
        #expect(PhoneEntry.displayText(for: "+447700900") == "+447 700 900")
        #expect(PhoneEntry.displayText(for: "") == "")
        #expect(PhoneEntry.accessibilityValue(for: "+12") == "plus 1 2")
    }

    @Test func padKeysHaveSpokenLabels() {
        #expect(!PhonePadKey.plus.accessibilityLabel.isEmpty)
        #expect(!PhonePadKey.delete.accessibilityLabel.isEmpty)
        #expect(PhonePadKey.digit(7).accessibilityLabel.contains("7"))
    }

    @Test func padKeysAreBigEnough() {
        #expect(GuestStyle.Size.numberKeyHeight >= 88)
    }
}

@MainActor
struct CameraHealthTests {
    @Test func assessRules() {
        #expect(CameraHealthMonitor.assess(startError: nil, frameAge: 0.1, secondsSinceStart: 0) == .ready)
        #expect(CameraHealthMonitor.assess(startError: nil, frameAge: nil, secondsSinceStart: 0) == .starting)
        let stale = CameraHealthMonitor.assess(startError: nil, frameAge: Constants.Camera.staleFrameAge + 1,
                                               secondsSinceStart: Constants.Camera.startGracePeriod)
        #expect(stale == .problem(CameraHealthMonitor.noFramesMessage))
        let failed = CameraHealthMonitor.assess(startError: "No camera.", frameAge: 0, secondsSinceStart: 0)
        #expect(failed.problemMessage?.hasPrefix("No camera.") == true)
        #expect(!failed.isReady)
    }

    @MainActor
    @Test func monitorRetriesAfterAFailedStart() async {
        var attempts = 0
        var now = Date(timeIntervalSince1970: 0)
        let monitor = CameraHealthMonitor(
            start: { attempts += 1; if attempts == 1 { throw CaptureError.noFrameAvailable } },
            frameAge: { attempts > 1 ? 0 : nil },
            now: { now })
        await monitor.attemptStart()
        #expect(monitor.health.problemMessage != nil)
        now += Constants.Camera.retryInterval
        await monitor.attemptStart()
        #expect(monitor.health == .ready)
        #expect(attempts == 2)
    }
}

struct CapturePipelineFreshnessTests {
    final class Clock: @unchecked Sendable {
        let value = OSAllocatedUnfairLock(initialState: 100.0)
        func advance(_ seconds: Double) { value.withLock { $0 += seconds } }
    }

    private func frame() -> SourceFrame {
        SourceFrame(image: ImageTestSupport.solid(.red, CGRect(x: 0, y: 0, width: 30, height: 40)), timestamp: 0)
    }

    @Test func staleFrameIsRefused() async throws {
        let clock = Clock()
        let pipeline = CapturePipeline(source: CountingFrameSource(), compositor: Compositor(),
                                       uptime: { clock.value.withLock { $0 } })
        let lease = pipeline.acquireCamera()
        defer { lease.release() }
        pipeline.receive(frame())
        _ = try await pipeline.captureStill()
        clock.advance(Constants.Camera.maxStillFrameAge + 0.1)
        await #expect(throws: CaptureError.noFrameAvailable) { try await pipeline.captureStill() }
    }

    @Test func releasingTheLastClaimForgetsTheFrame() async {
        let pipeline = CapturePipeline(source: CountingFrameSource(), compositor: Compositor())
        let lease = pipeline.acquireCamera()
        pipeline.receive(frame())
        #expect(pipeline.latestFrameAge() != nil)
        #expect(pipeline.previewImage() != nil)
        lease.release()
        #expect(pipeline.latestFrameAge() == nil)
        #expect(pipeline.previewImage() == nil)
        pipeline.receive(frame())   // A late frame after release is ignored.
        #expect(pipeline.latestFrameAge() == nil)
        await #expect(throws: CaptureError.noFrameAvailable) { try await pipeline.captureStill() }
    }
}

struct StorageValidationTests {
    @Test func snapshotIsCleanedOnLoad() throws {
        var bad = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "x")
        bad.photoCount = 0
        bad.countdownSeconds = 999
        let blank = SessionConfig(eventName: "  ", albumName: "", backdropID: "x")
        let snapshot = SessionStoreSnapshot(current: bad, recents: [bad, bad, blank])
        let clean = snapshot.validated()
        #expect(clean.current?.photoCount == Constants.Session.photoCountRange.lowerBound)
        #expect(clean.current?.countdownSeconds == Constants.Session.countdownRange.upperBound)
        #expect(clean.recents.count == 1)
        #expect(snapshot.dropsSessions(comparedTo: clean))
    }

    @MainActor
    @Test func fileStoreClampsWhatItLoads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileSessionStore(directory: directory)
        var bad = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "x")
        try store.save(bad)
        bad.photoCount = -4
        let data = try JSONEncoder().encode(SessionStoreSnapshot(current: bad, recents: [bad]))
        let file = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        try data.write(to: file)
        let reloaded = FileSessionStore(directory: directory)
        try reloaded.load()
        #expect(reloaded.current?.photoCount == Constants.Session.photoCountRange.lowerBound)
        try reloaded.eraseAll()
        #expect(reloaded.current == nil && reloaded.recents.isEmpty)
    }

    @Test func oversizedImportsAreRejectedBeforeDecoding() {
        #expect(throws: Never.self) { try CustomBackdropStore.validateImportSize(byteCount: 1_000) }
        #expect(throws: BackdropLibraryError.imageTooLarge) {
            try CustomBackdropStore.validateImportSize(byteCount: Constants.Backdrops.importMaxDataBytes + 1)
        }
        #expect(BackdropLibraryError.imageTooLarge.userMessage.contains("50 MB"))
    }

    @Test func serialQueueRunsOneAtATimeInOrder() async throws {
        let queue = SerialOperationQueue()
        let log = OSAllocatedUnfairLock(initialState: [String]())
        async let first: Void = queue.run {
            log.withLock { $0.append("a-start") }
            for _ in 0..<50 { await Task.yield() }
            log.withLock { $0.append("a-end") }
        }
        for _ in 0..<5 { await Task.yield() }
        async let second: Void = queue.run { log.withLock { $0.append("b") } }
        _ = try await (first, second)
        #expect(log.withLock { $0 } == ["a-start", "a-end", "b"])
    }
}
