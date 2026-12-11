@preconcurrency import AVFoundation
import CoreImage
import os
import UIKit

/// Front wide-angle camera via `AVCaptureSession` + `AVCaptureVideoDataOutput`.
///
/// Frames are rotated upright for the current portrait orientation (portrait or upside-down) using
/// `AVCaptureDevice.RotationCoordinator`, and are **not** mirrored (mirroring is the
/// compositor's job, so preview and stills stay identical).
///
/// Recovery: it observes the session's runtime-error, interruption and interruption-ended
/// notifications and the app returning to the foreground, and restarts the session on its own
/// queue whenever a screen still wants frames (`wantsRunning`).
final class CameraFrameSource: NSObject, FrameSource, @unchecked Sendable {
    let isSimulated = false

    var onFrame: (@Sendable (SourceFrame) -> Void)? {
        get { handler.withLock { $0.call } }
        set { handler.withLock { $0.call = newValue } }
    }

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.photobooth.camera.session")
    private let videoQueue = DispatchQueue(label: "com.photobooth.camera.video", qos: .userInitiated)
    /// The frame handler, boxed in a struct. A bare closure as the lock's state is re-wrapped in
    /// a conversion thunk on every `withLock`, so the handler read once per frame grew a level
    /// deeper each frame until the video thread ran out of stack.
    private struct Handler {
        var call: (@Sendable (SourceFrame) -> Void)?
    }

    private let handler = OSAllocatedUnfairLock(initialState: Handler())
    private var isConfigured = false            // sessionQueue only
    private var wantsRunning = false            // sessionQueue only: between start() and stop()
    private var observers: [NSObjectProtocol] = []
    private var device: AVCaptureDevice?        // set once during configuration
    @MainActor private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    @MainActor private var rotationObservation: NSKeyValueObservation?

    /// The front wide camera, if this device has one.
    static var frontCamera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    override init() {
        super.init()
        observeSession()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func permission() async -> CameraPermission {
        guard Self.frontCamera != nil else { return .unavailable }
        return Self.map(AVCaptureDevice.authorizationStatus(for: .video))
    }

    func requestPermission() async -> CameraPermission {
        let current = await permission()
        guard current == .notDetermined else { return current }
        _ = await AVCaptureDevice.requestAccess(for: .video)
        return await permission()
    }

    func start() async throws {
        let permission = await requestPermission()
        guard permission.isUsable else { throw FrameSourceError.permissionDenied(permission) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    try self.configureIfNeeded()
                    self.wantsRunning = true
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        await startRotationUpdates()
        AppLog.camera.info("Camera started")
    }

    func stop() {
        sessionQueue.async {
            self.wantsRunning = false
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    // MARK: - Recovery

    private func observeSession() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) {
                [weak self] note in
                let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
                AppLog.camera.error("Camera runtime error: \(error?.localizedDescription ?? "unknown", privacy: .public)")
                // Give media services a moment to come back before trying again.
                self?.restartIfWanted(after: Constants.Camera.retryInterval, reason: "runtime error")
            },
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { note in
                let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue ?? -1
                AppLog.camera.notice("Camera interrupted (reason \(reason, privacy: .public))")
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) {
                [weak self] _ in
                self?.restartIfWanted(after: 0, reason: "interruption ended")
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) {
                [weak self] _ in
                self?.restartIfWanted(after: 0, reason: "returned to foreground")
            },
        ]
    }

    /// Restarts the session on its queue if a screen still wants frames and it isn't running.
    private func restartIfWanted(after delay: TimeInterval, reason: String) {
        sessionQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.wantsRunning, self.isConfigured, !self.session.isRunning else { return }
            AppLog.camera.info("Restarting camera after \(reason, privacy: .public)")
            self.session.startRunning()
        }
    }

    // MARK: - Configuration (sessionQueue)

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        guard let camera = Self.frontCamera else { throw FrameSourceError.permissionDenied(.unavailable) }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            AppLog.camera.error("Camera input failed: \(error.localizedDescription, privacy: .public)")
            throw FrameSourceError.configurationFailed("input")
        }
        guard session.canAddInput(input), session.canAddOutput(output) else {
            AppLog.camera.error("Camera session cannot add input/output")
            throw FrameSourceError.configurationFailed("session")
        }
        session.addInput(input)
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: videoQueue)
        session.addOutput(output)
        if let connection = output.connection(with: .video) {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        device = camera
        isConfigured = true
    }

    // MARK: - Rotation (main actor; the coordinator publishes on main)

    @MainActor
    private func startRotationUpdates() {
        guard rotationCoordinator == nil, let device else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        rotationCoordinator = coordinator
        apply(angle: coordinator.videoRotationAngleForHorizonLevelCapture)
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) {
            [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelCapture
            self?.apply(angle: angle)
        }
    }

    private func apply(angle: CGFloat) {
        sessionQueue.async {
            guard let connection = self.output.connection(with: .video) else { return }
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            } else {
                AppLog.camera.error("Rotation angle \(angle, privacy: .public) unsupported")
            }
        }
    }

    private static func map(_ status: AVAuthorizationStatus) -> CameraPermission {
        switch status {
        case .authorized: .authorized
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }
}

extension CameraFrameSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let handler = handler.withLock({ $0.call }),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        handler(SourceFrame(image: CIImage(cvPixelBuffer: pixelBuffer), timestamp: time))
    }
}
