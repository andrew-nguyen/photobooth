import Foundation
import Testing
@testable import Photobooth

/// Setup's use of the shared camera: one claim per visit, no prompt just for opening Setup,
/// and a backdrop preview that never touches what guests capture.
@MainActor
struct AdminSetupCameraTests {
    let source = CountingFrameSource()
    let pipeline: CapturePipeline

    init() {
        pipeline = CapturePipeline(source: source, compositor: Compositor())
    }

    private func makeCamera() -> SetupCamera {
        SetupCamera(pipeline: pipeline)
    }

    @Test func appearClaimsAndAllowedCameraStarts() async {
        let camera = makeCamera()
        camera.appeared()
        camera.appeared()                          // A repeated onAppear doesn't double-claim.
        #expect(pipeline.activeUsers == 1)
        await camera.refresh()
        #expect(camera.permission == .authorized)
        #expect(camera.showsLivePreview)
        #expect(source.isRunning)
        camera.disappeared()
        #expect(pipeline.activeUsers == 0)
        #expect(!source.isRunning)
    }

    @Test func refreshAfterDisappearingStartsNothing() async {
        let camera = makeCamera()
        camera.appeared()
        camera.disappeared()
        await camera.refresh()                     // A late .task body after the screen went away.
        #expect(source.starts == 0)
        #expect(pipeline.activeUsers == 0)
    }

    @Test func deniedCameraIsExplainedNotStarted() async {
        source.permissionResult = .denied
        let camera = makeCamera()
        camera.appeared()
        await camera.refresh()
        #expect(!camera.showsLivePreview)
        #expect(camera.permission?.userMessage != nil)
        #expect(source.starts == 0)
        camera.disappeared()
    }

    @Test func previewIsThePlainCameraImage() throws {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 400)
        let camera = makeCamera()
        camera.appeared()
        defer { camera.disappeared() }
        pipeline.receive(SourceFrame(image: ImageTestSupport.solid(.red, rect), timestamp: 0))
        let preview = try #require(camera.preview.previewImage())
        #expect(preview.extent.size == rect.size)
        #expect(ImageTestSupport.isRed(ImageTestSupport.pixel(of: preview, at: CGPoint(x: 150, y: 200))))
    }
}
