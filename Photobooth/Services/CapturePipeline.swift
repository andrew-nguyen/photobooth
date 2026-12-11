import CoreImage
import os
import UIKit

/// Takes a still for the guest flow. Behind a protocol so the flow can be tested with fakes.
protocol PhotoCapturer: AnyObject, Sendable {
    /// The current camera frame, cropped to 3:4 and mirrored like the preview.
    func captureStill() async throws -> UIImage
}

/// Supplies the latest preview image. Called by the Metal view once per display frame.
protocol PreviewImageProvider: AnyObject, Sendable {
    /// Latest mirrored 3:4 camera image (origin `.zero`), or `nil` before the first frame.
    func previewImage() -> CIImage?
}

enum CaptureError: Error, UserFacingError {
    case noFrameAvailable

    var userMessage: String { "The camera isn't ready yet. Please try again." }
}

/// Live path: `FrameSource` → `Compositor` (3:4 crop + mirror). What guests see and get is
/// exactly what the camera sees; the session's backdrop is used only as the strip background.
///
/// The preview view pulls the latest frame on demand. Stills are refused if the newest frame is
/// older than `Constants.Camera.maxStillFrameAge`, so a stalled camera never yields an old photo,
/// and the last frame is forgotten when the last claim goes away.
final class CapturePipeline: PhotoCapturer, PreviewImageProvider, @unchecked Sendable {
    private struct LatestFrame {
        var frame: SourceFrame?
        /// `uptime()` when `frame` arrived.
        var arrival: TimeInterval = 0
    }

    let source: FrameSource
    let compositor: Compositor
    private let latest = OSAllocatedUnfairLock(initialState: LatestFrame())
    private let uptime: @Sendable () -> TimeInterval
    private let maxStillFrameAge: TimeInterval

    init(source: FrameSource, compositor: Compositor,
         maxStillFrameAge: TimeInterval = Constants.Camera.maxStillFrameAge,
         uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.source = source
        self.compositor = compositor
        self.maxStillFrameAge = maxStillFrameAge
        self.uptime = uptime
    }

    /// Screens currently claiming the camera. The source stops only when the count reaches zero.
    /// Every decision to stop is made under this lock, so it is ordered against every claim:
    /// a stop is always queued before the start of any claim made after it.
    private let users = OSAllocatedUnfairLock(initialState: 0)

    /// Number of outstanding claims.
    var activeUsers: Int { users.withLock { $0 } }

    /// Claims the camera for one screen. Synchronous, so call it from `onAppear` and release the
    /// lease from `onDisappear`: the claim is counted before any other screen can stop the camera,
    /// whatever order SwiftUI runs the two screens' callbacks in.
    func acquireCamera() -> CameraLease {
        users.withLock { $0 += 1 }
        return CameraLease(pipeline: self)
    }

    /// Claims and starts in one step. Balance with exactly one `stop()`. Prefer `acquireCamera()` in views.
    func start() async throws {
        users.withLock { $0 += 1 }
        try await startSource()
    }

    /// Releases one claim made with `start()`; stops the frame source when none are left.
    func stop() {
        releaseClaim()
    }

    /// Starts frames (prompting for camera access if needed). If every claim was released while
    /// the start was in flight, the source is stopped again right after, so it never runs unclaimed.
    fileprivate func startSource() async throws {
        source.onFrame = { [weak self] frame in self?.receive(frame) }
        defer { stopIfUnclaimed() }
        try await source.start()
    }

    fileprivate func releaseClaim() {
        users.withLock { count in
            count = max(0, count - 1)
            if count == 0 { stopAndForgetFrame() }
        }
    }

    private func stopIfUnclaimed() {
        users.withLock { count in
            if count == 0 { stopAndForgetFrame() }
        }
    }

    /// Stops the source and drops the last frame, so nothing stale is shown or captured when the
    /// camera starts again. Called with `users` locked.
    private func stopAndForgetFrame() {
        source.stop()
        latest.withLock { $0 = LatestFrame() }
    }

    /// Seconds since the newest frame arrived, or `nil` if there is none (stopped, or none yet).
    func latestFrameAge() -> TimeInterval? {
        let (frame, arrival) = latest.withLock { ($0.frame, $0.arrival) }
        guard frame != nil else { return nil }
        return max(0, uptime() - arrival)
    }

    func previewImage() -> CIImage? {
        guard let frame = latest.withLock({ $0.frame }) else { return nil }
        return compositor.photo(from: frame.image, mirrored: true)
    }

    func captureStill() async throws -> UIImage {
        let (frame, arrival) = latest.withLock { ($0.frame, $0.arrival) }
        guard let frame else { throw CaptureError.noFrameAvailable }
        let age = uptime() - arrival
        guard age <= maxStillFrameAge else {
            AppLog.camera.error("Still refused: newest frame is \(age, privacy: .public) s old")
            throw CaptureError.noFrameAvailable
        }
        let compositor = compositor
        return try await Task.detached(priority: .userInitiated) {
            try compositor.renderUIImage(compositor.photo(from: frame.image, mirrored: true))
        }.value
    }

    /// Records a new frame. Runs on the source's queue.
    func receive(_ frame: SourceFrame) {
        guard activeUsers > 0 else { return }   // A late frame after the last claim went away.
        let arrival = uptime()
        latest.withLock { $0 = LatestFrame(frame: frame, arrival: arrival) }
    }
}

/// One screen's claim on the shared camera, from `CapturePipeline.acquireCamera()`.
/// `release()` is idempotent, and a released lease can no longer start the camera.
final class CameraLease: @unchecked Sendable {
    private let pipeline: CapturePipeline
    private let isReleased = OSAllocatedUnfairLock(initialState: false)

    fileprivate init(pipeline: CapturePipeline) {
        self.pipeline = pipeline
    }

    deinit { release() }

    /// Starts frames for this claim (prompting for camera access if needed). No-op once released.
    func start() async throws {
        guard !isReleased.withLock({ $0 }) else { return }
        try await pipeline.startSource()
    }

    /// Gives the claim back; the camera stops when no claims remain. Extra calls do nothing.
    func release() {
        let wasReleased = isReleased.withLock { released -> Bool in
            defer { released = true }
            return released
        }
        if !wasReleased { pipeline.releaseClaim() }
    }
}
