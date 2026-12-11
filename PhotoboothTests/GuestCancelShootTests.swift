import Foundation
import Testing
@testable import Photobooth

/// Cancel on the countdown stops the shoot: back to the start screen, nothing kept.
@MainActor
struct GuestCancelShootTests {
    let harness = FlowHarness()

    /// Starts a shoot and cancels at the first countdown tick of `shot`.
    private func cancel(duringCountdownFor shot: Int, in model: GuestFlowModel) async {
        var cancelled = false
        harness.onSleep = { model in
            guard !cancelled, case .countdown(let current, _, _) = model.state, current == shot else { return }
            cancelled = true
            model.cancelShoot()
        }
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
    }

    @Test func cancelDuringTheFirstCountdownReturnsToStart() async {
        let model = harness.makeModel()
        await cancel(duringCountdownFor: 1, in: model)
        #expect(model.state == .attract)
        #expect(harness.saver.saved.isEmpty)
        #expect(harness.saver.savedImages.isEmpty)
        #expect(model.errorMessage == nil)
    }

    @Test func cancelAfterSomePhotosDiscardsThem() async {
        let model = harness.makeModel(photos: 3)
        await cancel(duringCountdownFor: 3, in: model)
        #expect(model.state == .attract)
        #expect(harness.saver.saved.isEmpty, "an unfinished set is never saved")
        #expect(harness.saver.savedImages.isEmpty)
        #expect(!harness.statesAtSleep.contains { if case .composing = $0 { true } else { false } })
    }

    @Test func aNewShootWorksAfterCancelling() async {
        let model = harness.makeModel(photos: 2)
        await cancel(duringCountdownFor: 2, in: model)
        harness.onSleep = nil
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
        guard case .review(let set) = model.state else { Issue.record("expected review, got \(model.state)"); return }
        #expect(set.photos.count == 2)
        #expect(harness.saver.saved.count == 1)
        #expect(model.canRetake)
    }

    @Test func cancelDoesNothingOutsideTheCountdown() async {
        let model = harness.makeModel(photos: 1)
        model.cancelShoot()
        #expect(model.state == .attract)
        model.start()
        await model.flowTask?.value
        guard case .review = model.state else { Issue.record("expected review, got \(model.state)"); return }
        model.cancelShoot()
        if case .review = model.state {} else { Issue.record("cancel must not leave review") }
        #expect(!model.canCancelShoot)
    }

    @Test func cancelIsOfferedOnlyDuringTheCountdown() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        var offered: [Bool] = []
        harness.onSleep = { offered.append($0.canCancelShoot) }
        #expect(!model.canCancelShoot)
        model.start()
        await model.flowTask?.value
        // One countdown tick (offered), then the freeze after the shot (not offered).
        #expect(offered.prefix(2) == [true, false])
    }
}
