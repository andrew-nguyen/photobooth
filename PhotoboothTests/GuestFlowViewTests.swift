import SwiftUI
import Testing
import UIKit
@testable import Photobooth

/// Hosts `GuestFlowView` at portrait iPad size and re-lays it out at every model sleep, so each
/// countdown tick and frozen shot is rendered. Closures hold the box strongly (not `unowned`),
/// because the hosted view's tasks can outlive a test.
@MainActor
private final class GuestViewHarness {
    static let portraitIPad = CGRect(x: 0, y: 0, width: 834, height: 1194)

    let services = AppServices.fakes()
    var controller: UIHostingController<AnyView>?
    weak var model: GuestFlowModel?
    var seen: Set<GuestScreen> = []

    func makeModel(photos: Int, countdown: Int) -> GuestFlowModel {
        let session = SessionConfig(eventName: "Gala", albumName: "Gala Album", photoCount: photos,
                                    countdownSeconds: countdown, backdropID: Constants.Backdrops.fallbackID)
        let dependencies = GuestFlowDependencies(
            capturer: FakePhotoCapturer(), stripComposer: FakeStripComposer(),
            photoSaver: FakePhotoLibrarySaver(), composeAvailability: FakeComposeAvailability(),
            sleep: { [self] _ in
                render()
                await Task.yield()
                try Task.checkCancellation()
            })
        let model = GuestFlowModel(session: session, dependencies: dependencies)
        self.model = model
        let controller = UIHostingController(rootView: AnyView(GuestFlowView(model: model).environment(services)))
        controller.view.frame = Self.portraitIPad
        self.controller = controller
        render()
        return model
    }

    func render() {
        guard let model, let view = controller?.view else { return }
        seen.insert(GuestScreen(model.state))
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }
}

@MainActor
struct GuestFlowViewTests {
    private let harness = GuestViewHarness()

    @Test func laysOutEveryGuestScreen() async {
        let model = harness.makeModel(photos: 2, countdown: 1)

        model.start()
        await model.flowTask?.value
        harness.render()

        model.chooseSend()
        model.selectContactKind(.email)
        model.contactInput = "guest@example.com"
        harness.render()
        #expect(model.isContactValid)

        model.skip()
        harness.render()
        await model.flowTask?.value
        harness.render()
        model.stopIdleMonitoring()

        #expect(harness.seen.isSuperset(of: [
            .attract, .countdown, .captured(shot: 1), .captured(shot: 2), .review, .send, .done,
        ]))
        #expect(model.state == .attract)
        #expect(harness.controller?.view.bounds.size == GuestViewHarness.portraitIPad.size)
    }

    @Test func retakeIsOfferedOncePerTurn() async {
        let model = harness.makeModel(photos: 1, countdown: 1)
        model.start()
        await model.flowTask?.value
        harness.render()
        #expect(model.canRetake)

        model.retake()
        await model.flowTask?.value
        harness.render()
        #expect(!model.canRetake)
        model.stopIdleMonitoring()
    }
}
