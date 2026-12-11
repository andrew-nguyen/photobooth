import CoreImage
import Foundation
import os

/// Stand-in camera for the simulator (or devices without a front camera): an illustrated
/// person in a room, swaying gently at ~15 fps.
final class SimulatedFrameSource: FrameSource, @unchecked Sendable {
    let isSimulated = true

    var onFrame: (@Sendable (SourceFrame) -> Void)? {
        get { state.withLock { $0.onFrame } }
        set { state.withLock { $0.onFrame = newValue } }
    }

    private struct State {
        var onFrame: (@Sendable (SourceFrame) -> Void)?
        var timer: DispatchSourceTimer?
        var startTime: TimeInterval = 0
        var layers: Layers?
    }

    private struct Layers {
        let room: CIImage
        let person: CIImage
    }

    private let queue = DispatchQueue(label: "com.photobooth.simulated-frames", qos: .userInitiated)
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let renderer: SampleSceneRenderer

    init(renderer: SampleSceneRenderer = SampleSceneRenderer()) {
        self.renderer = renderer
    }

    func permission() async -> CameraPermission { .authorized }
    func requestPermission() async -> CameraPermission { .authorized }

    func start() async throws {
        let layers = try state.withLock { $0.layers } ?? makeLayers()
        state.withLock { state in
            state.layers = layers
            guard state.timer == nil else { return }
            state.startTime = ProcessInfo.processInfo.systemUptime
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 1.0 / Constants.Simulator.framesPerSecond)
            timer.setEventHandler { [weak self] in self?.emitFrame() }
            state.timer = timer
            timer.resume()
        }
        AppLog.camera.info("Simulated frame source started")
    }

    func stop() {
        state.withLock { state in
            state.timer?.cancel()
            state.timer = nil
        }
    }

    /// The frame at `time` seconds into the sway. Exposed for tests.
    func frame(at time: TimeInterval) throws -> SourceFrame {
        let layers = try state.withLock { $0.layers } ?? makeLayers()
        let phase = sin(2 * .pi * time / Constants.Simulator.swayPeriod)
        let pivot = CGPoint(x: layers.room.extent.midX, y: 0)
        let transform = CGAffineTransform(translationX: -pivot.x, y: -pivot.y)
            .concatenating(CGAffineTransform(rotationAngle: Constants.Simulator.swayTilt * phase))
            .concatenating(CGAffineTransform(translationX: pivot.x + Constants.Simulator.swayAmplitude * phase, y: pivot.y))
        let extent = layers.room.extent
        let image = layers.person.transformed(by: transform).composited(over: layers.room).cropped(to: extent)
        return SourceFrame(image: image, timestamp: time)
    }

    private func emitFrame() {
        let (handler, start) = state.withLock { ($0.onFrame, $0.startTime) }
        guard let handler else { return }
        do {
            handler(try frame(at: ProcessInfo.processInfo.systemUptime - start))
        } catch {
            AppLog.camera.error("Simulated frame failed: \(error.localizedDescription, privacy: .public)")
            stop()
        }
    }

    private func makeLayers() throws -> Layers {
        guard let scene = renderer.render() else {
            throw FrameSourceError.configurationFailed("Sample scene could not be drawn")
        }
        let layers = Layers(room: CIImage(cgImage: scene.room), person: CIImage(cgImage: scene.person))
        state.withLock { $0.layers = layers }
        return layers
    }
}
