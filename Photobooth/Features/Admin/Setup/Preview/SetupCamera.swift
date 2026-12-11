import Observation

/// The Setup screen's use of the shared camera: one `CameraLease` taken on appear and given back on
/// disappear, and the camera permission as the preview band explains it. The preview is the plain
/// camera image, exactly what guests will see and get.
@MainActor
@Observable
final class SetupCamera {
    /// `nil` while still checking.
    private(set) var permission: CameraPermission?
    /// Plain-language problem starting the preview, if any.
    private(set) var problem: String?
    @ObservationIgnored private let pipeline: CapturePipeline
    @ObservationIgnored private var lease: CameraLease?

    init(pipeline: CapturePipeline) {
        self.pipeline = pipeline
    }

    convenience init(services: AppServices) {
        self.init(pipeline: services.pipeline)
    }

    /// Draws the live camera (3:4, mirrored).
    var preview: any PreviewImageProvider { pipeline }

    var showsLivePreview: Bool { permission == .authorized && problem == nil }

    /// Call from `onAppear`: claims the camera synchronously.
    func appeared() {
        if lease == nil { lease = pipeline.acquireCamera() }
    }

    /// Call from `onDisappear`: gives the claim back (the camera stops if nobody else holds it).
    func disappeared() {
        lease?.release()
        lease = nil
    }

    /// Re-reads the permission and starts the preview if the camera is allowed. Never prompts,
    /// so simply opening Setup doesn't ask for anything.
    func refresh() async {
        permission = await pipeline.source.permission()
        await startIfAllowed()
    }

    /// "Allow Camera": prompts if the question hasn't been asked yet, then starts the preview.
    func requestAccess() async {
        permission = await pipeline.source.requestPermission()
        await startIfAllowed()
    }

    private func startIfAllowed() async {
        guard permission == .authorized, let lease else { return }
        do {
            try await lease.start()
            problem = nil
        } catch {
            AppLog.camera.error("Setup preview start failed: \(error.localizedDescription, privacy: .public)")
            problem = (error as? UserFacingError)?.userMessage ?? "The camera preview could not be started."
        }
    }
}
