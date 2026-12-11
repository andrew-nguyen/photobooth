import Foundation
import Testing
@testable import Photobooth

/// A controllable clock plus an instant sleeper that records what was slept and which
/// state the model was in at each sleep.
@MainActor
final class FlowHarness {
    var now = Date(timeIntervalSince1970: 1_000_000)
    var sleeps: [Duration] = []
    var statesAtSleep: [GuestFlowState] = []
    var onSleep: ((GuestFlowModel) -> Void)?
    weak var model: GuestFlowModel?

    let capturer: FakePhotoCapturer
    let saver: FakePhotoLibrarySaver

    init(capturer: FakePhotoCapturer = FakePhotoCapturer(), saver: FakePhotoLibrarySaver = FakePhotoLibrarySaver()) {
        self.capturer = capturer
        self.saver = saver
    }

    func makeModel(photos: Int = 3, countdown: Int = 2, availability: FakeComposeAvailability = FakeComposeAvailability())
        -> GuestFlowModel {
        let session = SessionConfig(eventName: "Gala", albumName: "Gala Album", photoCount: photos,
                                    countdownSeconds: countdown, backdropID: "x")
        let dependencies = GuestFlowDependencies(
            capturer: capturer, stripComposer: FakeStripComposer(), photoSaver: saver,
            composeAvailability: availability,
            now: { [unowned self] in self.now },
            sleep: { [unowned self] duration in
                self.sleeps.append(duration)
                if let model = self.model {
                    self.statesAtSleep.append(model.state)
                    self.onSleep?(model)
                }
                await Task.yield()
                try Task.checkCancellation()
            })
        let model = GuestFlowModel(session: session, dependencies: dependencies)
        self.model = model
        return model
    }
}

@MainActor
struct GuestFlowModelTests {
    let harness = FlowHarness()

    private func runToReview(_ model: GuestFlowModel) async {
        model.start()
        await model.flowTask?.value
    }

    @Test func startsInAttract() {
        let model = harness.makeModel()
        #expect(model.state == .attract)
        #expect(!model.canRetake)
    }

    @Test func countdownThenCaptureForEveryShot() async {
        let model = harness.makeModel(photos: 2, countdown: 3)
        await runToReview(model)
        let countdowns = harness.statesAtSleep.compactMap { state -> String? in
            switch state {
            case let .countdown(shot, total, remaining): "c\(shot)/\(total):\(remaining)"
            case let .captured(shot, total, _): "f\(shot)/\(total)"
            default: nil
            }
        }
        #expect(countdowns == ["c1/2:3", "c1/2:2", "c1/2:1", "f1/2", "c2/2:3", "c2/2:2", "c2/2:1", "f2/2"])
        #expect(harness.sleeps.filter { $0 == .seconds(1) }.count == 8)
        #expect(harness.capturer.captureCount == 2)
        guard case .review(let set) = model.state else {
            Issue.record("expected review, got \(model.state)")
            return
        }
        #expect(set.photos.count == 2)
        #expect(model.canRetake)
    }

    @Test func startIsIgnoredOutsideAttract() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.start()
        #expect(model.flowTask == nil || harness.capturer.captureCount == 1)
        if case .review = model.state {} else { Issue.record("start() must not leave review") }
    }

    @Test func savesEverySetIncludingRetakes() async {
        let model = harness.makeModel(photos: 3, countdown: 1)
        await runToReview(model)
        await model.saveTask?.value
        #expect(model.saveStatus == .saved)
        #expect(harness.saver.saved.count == 1)
        #expect(harness.saver.saved.first?.imageCount == 4)   // 3 photos + strip
        #expect(harness.saver.saved.first?.albumName == "Gala Album")

        model.retake()
        await model.flowTask?.value
        await model.saveTask?.value
        #expect(harness.saver.saved.count == 2)
        #expect(harness.saver.saved[0].setID != harness.saver.saved[1].setID)
    }

    @Test func retakeOnlyOncePerTurn() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        #expect(model.canRetake)
        model.retake()
        await model.flowTask?.value
        #expect(!model.canRetake)
        let captures = harness.capturer.captureCount
        model.retake()
        #expect(model.flowTask == nil || harness.capturer.captureCount == captures)
        if case .review = model.state {} else { Issue.record("second retake must be ignored") }
        #expect(harness.capturer.captureCount == 2)
    }

    @Test func retakeIsRestoredForNextGuest() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.retake()
        await model.flowTask?.value
        model.chooseSend()
        model.skip()
        await model.flowTask?.value
        #expect(model.state == .attract)
        await runToReview(model)
        #expect(model.canRetake)
    }

    @Test func saveFailureShowsBannerAndFlowContinues() async {
        let failing = FlowHarness(saver: FakePhotoLibrarySaver(failure: .accessDenied(.denied)))
        let model = failing.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        await model.saveTask?.value
        guard case .failed(let message) = model.saveStatus else {
            Issue.record("expected failed save status")
            return
        }
        #expect(message.contains("Settings"))
        if case .review = model.state {} else { Issue.record("flow must stay in review") }
        model.dismissSaveBanner()
        #expect(model.saveStatus == .idle)
        model.chooseSend()
        if case .send = model.state {} else { Issue.record("send must still work") }
    }

    @Test func captureFailureReturnsToAttractWithMessage() async {
        let failing = FlowHarness(capturer: FakePhotoCapturer(failure: CaptureError.noFrameAvailable))
        let model = failing.makeModel(photos: 2, countdown: 1)
        await runToReview(model)
        #expect(model.state == .attract)
        #expect(model.errorMessage == CaptureError.noFrameAvailable.userMessage)
        #expect(failing.saver.saved.isEmpty)
        model.dismissError()
        #expect(model.errorMessage == nil)
    }

    @Test func sendWithValidEmailOpensCompose() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.chooseSend()
        model.selectContactKind(.email)
        model.contactInput = "guest@"
        #expect(!model.isContactValid)
        model.submitContact()
        #expect(model.composeRequest == nil)
        model.contactInput = "guest@example.com"
        #expect(model.isContactValid)
        model.submitContact()
        let request = model.composeRequest
        #expect(request?.method == .email(address: "guest@example.com"))
        #expect(request?.subject == "Your photos from Gala")
        #expect(request?.attachment.isEmpty == false)
    }

    @Test func composeUnavailableShowsAlertAndStays() async {
        let model = harness.makeModel(photos: 1, countdown: 1, availability: FakeComposeAvailability(
            canSendMail: false, canSendText: false, canSendTextAttachments: false))
        await runToReview(model)
        model.chooseSend()
        model.contactInput = "555 123 4567"
        model.submitContact()
        #expect(model.composeRequest == nil)
        #expect(model.alertMessage?.contains("Email") == true)
        model.dismissAlert()
        #expect(model.alertMessage == nil)
        if case .send = model.state {} else { Issue.record("should stay on send") }
    }

    @Test func switchingKindClearsInput() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        model.contactInput = "5551234567"
        model.selectContactKind(.email)
        #expect(model.contactInput.isEmpty)
        #expect(model.contactKind == .email)
    }

    @Test func composeOutcomes() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.chooseSend()
        model.contactInput = "5551234567"
        model.submitContact()
        model.composeFinished(.cancelled)
        #expect(model.composeRequest == nil)
        if case .send = model.state {} else { Issue.record("cancel stays on send") }
        model.submitContact()
        model.composeFinished(.failed)
        #expect(model.alertMessage != nil)
        model.submitContact()
        model.composeFinished(.sent)
        #expect(model.state == .done)
        #expect(model.contactInput.isEmpty)
        await model.flowTask?.value
        #expect(model.state == .attract)
        #expect(harness.sleeps.last == Constants.Guest.doneDisplayDuration)
    }

    @Test func skipGoesToDoneThenAttract() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.chooseSend()
        model.contactInput = "guest@example.com"
        model.skip()
        #expect(model.state == .done)
        #expect(model.contactInput.isEmpty)
        await model.flowTask?.value
        #expect(model.state == .attract)
    }

    @Test func idleResetAfter60sOnReview() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        harness.now += 59
        #expect(!model.checkIdle())
        model.registerInteraction()
        harness.now += 59
        #expect(!model.checkIdle())
        harness.now += 1
        #expect(model.checkIdle())
        #expect(model.state == .attract)
    }

    @Test func idleResetClearsContactOnSend() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        await runToReview(model)
        model.chooseSend()
        model.contactInput = "guest@example.com"
        harness.now += 61
        #expect(model.checkIdle())
        #expect(model.state == .attract)
        #expect(model.contactInput.isEmpty)
    }

    @Test func noIdleResetOnAttractOrWithComposeOpen() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        harness.now += 120
        #expect(!model.checkIdle())
        await runToReview(model)
        model.chooseSend()
        model.selectContactKind(.email)
        model.contactInput = "guest@example.com"
        model.submitContact()
        #expect(model.composeRequest != nil)
        harness.now += 120
        #expect(!model.checkIdle())
        if case .send = model.state {} else { Issue.record("compose open must block idle reset") }
    }

    @Test func noIdleResetDuringCountdown() async {
        let model = harness.makeModel(photos: 1, countdown: 2)
        var resets: [Bool] = []
        harness.onSleep = { [harness] model in
            harness.now += 120
            resets.append(model.checkIdle())
        }
        await runToReview(model)
        #expect(resets.allSatisfy { !$0 })
        #expect(!resets.isEmpty)
        if case .review = model.state {} else { Issue.record("countdown must not be interrupted by idle reset") }
    }

    @Test func resetCancelsRunningCountdown() async {
        let model = harness.makeModel(photos: 3, countdown: 3)
        harness.onSleep = { model in
            if case .countdown(1, _, 2) = model.state { model.reset() }
        }
        await runToReview(model)
        #expect(model.state == .attract)
        #expect(harness.capturer.captureCount == 0)
        #expect(harness.saver.saved.isEmpty)
    }

    @Test func updateSessionChangesPhotoCount() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        var session = model.session
        session.photoCount = 4
        model.updateSession(session)
        await runToReview(model)
        #expect(harness.capturer.captureCount == 4)
    }
}
