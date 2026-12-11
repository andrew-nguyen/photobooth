import Foundation
import os
import Testing
import UIKit
@testable import Photobooth

/// Records the scale and background of every strip composed.
final class ScaleRecordingComposer: StripComposing, @unchecked Sendable {
    struct Call: Equatable {
        let scale: CGFloat
        /// Width of the background image, which the tests use to tell backgrounds apart.
        let backgroundWidth: CGFloat?
        let font: CaptionFont
        var fit: BackdropFit = .fill
    }

    private let state = OSAllocatedUnfairLock(initialState: [Call]())
    var calls: [Call] { state.withLock { $0 } }

    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, artwork: StripArtwork?, scale: CGFloat) -> UIImage {
        state.withLock { $0.append(Call(scale: scale, backgroundWidth: artwork?.image.size.width, font: font, fit: artwork?.fit ?? .fill)) }
        return FakePhotoCapturer.solidImage(size: CGSize(width: 10, height: 30), color: .white)
    }
}

/// The guest picks a strip after the photos when the session has more than one background.
@MainActor
struct GuestStripChoiceTests {
    let composer = ScaleRecordingComposer()
    let saver = FakePhotoLibrarySaver()
    var now = Date(timeIntervalSince1970: 1_000_000)
    /// Background image width for each id, so composed strips can be matched to backgrounds.
    let widths: [String: CGFloat] = ["roses": 11, "snow": 12, "gold": 13]

    private func makeModel(backdrops: [String] = ["roses", "snow", "gold"], clock: @escaping @MainActor () -> Date = Date.init)
        -> GuestFlowModel {
        let session = SessionConfig(eventName: "Gala\nNight", albumName: "Gala Album", photoCount: 2,
                                    countdownSeconds: 1, backdropIDs: backdrops, captionFont: .didot)
        let widths = self.widths
        return GuestFlowModel(session: session, dependencies: GuestFlowDependencies(
            capturer: FakePhotoCapturer(), stripComposer: composer, photoSaver: saver,
            composeAvailability: FakeComposeAvailability(),
            stripBackground: { id in
                widths[id].map { FakePhotoCapturer.solidImage(size: CGSize(width: $0, height: 20), color: .blue) }
            },
            now: clock,
            sleep: { _ in await Task.yield(); try Task.checkCancellation() }))
    }

    private func runToChoosing(_ model: GuestFlowModel) async throws -> StripChoices {
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
        guard case .choosing(let choices) = model.state else {
            Issue.record("expected choosing, got \(model.state)")
            throw CancellationError()
        }
        return choices
    }

    @Test func photosAreSavedAtOnceAndEveryBackgroundGetsAPreview() async throws {
        let model = makeModel()
        let choices = try await runToChoosing(model)
        #expect(choices.options.map(\.backdropID) == ["roses", "snow", "gold"])
        #expect(choices.photos.count == 2)
        #expect(saver.savedImages == [.init(imageCount: 2, albumName: "Gala Album")])
        #expect(saver.saved.isEmpty, "no strip is saved until one is picked")
        #expect(composer.calls == [11, 12, 13].map {
            .init(scale: Constants.Strip.previewScale, backgroundWidth: $0, font: .didot)
        })
        #expect(model.canRetake)
    }

    @Test func tappingAStripComposesItFullSizeSavesItAndGoesToSend() async throws {
        let model = makeModel()
        let choices = try await runToChoosing(model)
        model.chooseStrip(backdropID: "snow")
        #expect(model.state == .composing)
        await model.flowTask?.value
        await model.saveTask?.value
        guard case .send(let set) = model.state else { Issue.record("expected send, got \(model.state)"); return }
        #expect(set.id == choices.id)
        #expect(set.stripJPEG != nil)
        #expect(composer.calls.last == .init(scale: 1, backgroundWidth: 12, font: .didot))
        #expect(saver.savedImages == [
            .init(imageCount: 2, albumName: "Gala Album"), .init(imageCount: 1, albumName: "Gala Album"),
        ])
        #expect(!model.canRetake)
    }

    @Test func aBackgroundThatIsNotInTheSetIsIgnored() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.chooseStrip(backdropID: "not-offered")
        guard case .choosing = model.state else { Issue.record("must stay on the carousel"); return }
    }

    @Test func retakeFromTheCarouselSavesTheDefaultStripAndRetakesOnce() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.retake()
        await model.pendingStripTask?.value
        await model.saveTask?.value
        #expect(composer.calls.contains(.init(scale: 1, backgroundWidth: 11, font: .didot)), "default background, full size")
        #expect(saver.savedImages.contains(.init(imageCount: 1, albumName: "Gala Album")))
        await model.flowTask?.value
        guard case .choosing = model.state else { Issue.record("expected the carousel again, got \(model.state)"); return }
        #expect(!model.canRetake)
        model.retake()
        guard case .choosing = model.state else { Issue.record("a second retake must be ignored"); return }
    }

    @Test func walkingAwayFromTheCarouselSavesTheDefaultStrip() async throws {
        let clock = Clock()
        let model = makeModel(clock: { clock.now })
        _ = try await runToChoosing(model)
        clock.now += Constants.Guest.idleTimeout + 1
        #expect(model.checkIdle())
        #expect(model.state == .attract)
        await model.pendingStripTask?.value
        await model.saveTask?.value
        #expect(composer.calls.last == .init(scale: 1, backgroundWidth: 11, font: .didot))
        #expect(saver.savedImages.last == .init(imageCount: 1, albumName: "Gala Album"))
    }

    @Test func aSessionChangeWhileChoosingStillSavesToTheOldAlbum() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.updateSession(SessionConfig(eventName: "Other", albumName: "Other Album", backdropID: "gold"))
        await model.pendingStripTask?.value
        await model.saveTask?.value
        #expect(saver.savedImages.last == .init(imageCount: 1, albumName: "Gala Album"))
        #expect(composer.calls.last == .init(scale: 1, backgroundWidth: 11, font: .didot))
    }

    @Test func oneBackgroundKeepsTheSingleStripReviewScreen() async {
        let model = makeModel(backdrops: ["snow"])
        model.start()
        await model.flowTask?.value
        await model.saveTask?.value
        guard case .review = model.state else { Issue.record("expected review, got \(model.state)"); return }
        #expect(composer.calls == [.init(scale: 1, backgroundWidth: 12, font: .didot)])
        #expect(saver.saved.map(\.imageCount) == [3])
        #expect(saver.savedImages.isEmpty)
    }

    @Test func messageSubjectUsesTheTitleOnOneLine() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.chooseStrip(backdropID: "roses")
        await model.flowTask?.value
        model.selectContactKind(.email)
        model.contactInput = "guest@example.com"
        model.submitContact()
        #expect(model.composeRequest?.subject.contains("Gala Night") == true)
    }

    @Test func choosingScreenIsItsOwnScreenWithoutTheLivePreview() async throws {
        let choices = try await runToChoosing(makeModel())
        #expect(GuestScreen(.choosing(choices)) == .choosing)
        #expect(!GuestScreen.choosing.showsLivePreview)
        #expect(!GuestFlowState.choosing(choices).isCapturing)
    }
}

@MainActor
final class Clock {
    var now = Date(timeIntervalSince1970: 1_000_000)
}

extension GuestStripChoiceTests {
    @Test func eachStripIsComposedWithItsBackgroundsFit() async throws {
        let session = SessionConfig(eventName: "Gala", albumName: "Gala Album", photoCount: 1,
                                    countdownSeconds: 1, backdropIDs: ["roses", "snow"])
        let model = GuestFlowModel(session: session, dependencies: GuestFlowDependencies(
            capturer: FakePhotoCapturer(), stripComposer: composer, photoSaver: saver,
            composeAvailability: FakeComposeAvailability(),
            stripBackground: { _ in FakePhotoCapturer.solidImage(size: CGSize(width: 9, height: 16), color: .brown) },
            stripBackgroundFit: { $0 == "snow" ? .frame : .fill },
            sleep: { _ in await Task.yield(); try Task.checkCancellation() }))
        _ = try await runToChoosing(model)
        #expect(composer.calls.map(\.fit) == [.fill, .frame])
        model.chooseStrip(backdropID: "snow")
        await model.flowTask?.value
        #expect(composer.calls.last?.fit == .frame)
        #expect(composer.calls.last?.scale == 1)
    }

    // MARK: Confirming the tapped strip

    @Test func tappingAStripAsksForConfirmationWithoutSavingIt() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.proposeStrip(backdropID: "snow")
        #expect(model.proposedStripID == "snow")
        if case .choosing = model.state {} else { Issue.record("should stay on the carousel state") }
        #expect(saver.saved.isEmpty)
        #expect(composer.calls.count == 3, "nothing is composed full size before confirming")
    }

    @Test func backReturnsToTheCarousel() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.proposeStrip(backdropID: "snow")
        model.cancelProposedStrip()
        #expect(model.proposedStripID == nil)
        if case .choosing = model.state {} else { Issue.record("should stay on the carousel state") }
        #expect(model.canRetake)
    }

    @Test func confirmingComposesTheProposedStripAndGoesToSend() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.proposeStrip(backdropID: "gold")
        model.confirmProposedStrip()
        await model.flowTask?.value
        await model.saveTask?.value
        if case .send = model.state {} else { Issue.record("expected send, got \(model.state)") }
        #expect(model.proposedStripID == nil)
        #expect(composer.calls.last == .init(scale: 1, backgroundWidth: 13, font: .didot))
    }

    @Test func unknownStripAndConfirmWithoutProposalAreIgnored() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.proposeStrip(backdropID: "nope")
        #expect(model.proposedStripID == nil)
        model.confirmProposedStrip()
        if case .choosing = model.state {} else { Issue.record("should stay on the carousel state") }
    }

    @Test func resetWhileConfirmingClearsTheProposalAndSavesTheDefaultStrip() async throws {
        let model = makeModel()
        _ = try await runToChoosing(model)
        model.proposeStrip(backdropID: "snow")
        model.reset()
        await model.pendingStripTask?.value
        await model.saveTask?.value
        #expect(model.proposedStripID == nil)
        #expect(model.state == .attract)
        #expect(composer.calls.last == .init(scale: 1, backgroundWidth: 11, font: .didot))
    }
}
