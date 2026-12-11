import CoreImage
import Foundation
import os
import Testing
@testable import Photobooth

/// Counts source starts/stops and records their order. `start()` can be held open to simulate a
/// start still in flight (e.g. waiting for the permission prompt) when a screen goes away.
final class CountingFrameSource: FrameSource, @unchecked Sendable {
    let isSimulated = true
    var onFrame: (@Sendable (SourceFrame) -> Void)?
    var permissionResult: CameraPermission = .authorized
    private let lock = OSAllocatedUnfairLock(initialState: [String]())
    private var gate: CheckedContinuation<Void, Never>?
    private var holdsStart = false

    /// "start" / "stop" in the order the camera would see them.
    var events: [String] { lock.withLock { $0 } }
    var starts: Int { events.filter { $0 == "start" }.count }
    var stops: Int { events.filter { $0 == "stop" }.count }
    /// True when the camera would be running after the recorded events.
    var isRunning: Bool { events.last == "start" }

    /// Makes the next `start()` wait until `releaseStart()`.
    func holdNextStart() { holdsStart = true }

    func releaseStart() {
        gate?.resume()
        gate = nil
    }

    var isStartPending: Bool { gate != nil }

    func permission() async -> CameraPermission { permissionResult }
    func requestPermission() async -> CameraPermission { permissionResult }

    func start() async throws {
        if holdsStart {
            holdsStart = false
            await withCheckedContinuation { gate = $0 }
        }
        lock.withLock { $0.append("start") }
    }

    func stop() { lock.withLock { $0.append("stop") } }
}

@MainActor
struct RouterCameraLeaseTests {
    let source = CountingFrameSource()
    let pipeline: CapturePipeline

    init() {
        pipeline = CapturePipeline(source: source, compositor: Compositor())
    }

    @Test func nextScreenAppearingFirstKeepsCameraRunning() async throws {
        let guest = pipeline.acquireCamera()
        try await guest.start()
        let setup = pipeline.acquireCamera()       // Setup's onAppear runs before the guest's onDisappear…
        guest.release()                            // …which lands late: must not stop the camera.
        try await setup.start()
        #expect(source.stops == 0)
        #expect(source.isRunning)
        #expect(pipeline.activeUsers == 1)
        setup.release()
        #expect(source.stops == 1)
        #expect(!source.isRunning)
    }

    @Test func previousScreenDisappearingFirstRestartsInOrder() async throws {
        let setup = pipeline.acquireCamera()
        try await setup.start()
        setup.release()                            // Setup goes first: camera stops…
        let guest = pipeline.acquireCamera()
        try await guest.start()                    // …and the guest's start is queued after that stop.
        #expect(source.events == ["start", "stop", "start"])
        #expect(source.isRunning)
        guest.release()
    }

    @Test func releaseIsIdempotentAndCannotStealAnotherClaim() async throws {
        let guest = pipeline.acquireCamera()
        let setup = pipeline.acquireCamera()
        try await setup.start()
        guest.release()
        guest.release()                            // A duplicate onDisappear.
        #expect(pipeline.activeUsers == 1)
        #expect(source.isRunning)
        setup.release()
        #expect(pipeline.activeUsers == 0)
    }

    @Test func startStillInFlightWhenReleasedEndsStopped() async throws {
        source.holdNextStart()
        let setup = pipeline.acquireCamera()
        let starting = Task { try await setup.start() }
        while !source.isStartPending { await Task.yield() }
        setup.release()                            // Screen left while the start was pending.
        source.releaseStart()
        try await starting.value
        #expect(source.events == ["stop", "start", "stop"])
        #expect(!source.isRunning)
    }

    @Test func releasedLeaseCannotStartTheCamera() async throws {
        let lease = pipeline.acquireCamera()
        lease.release()
        try await lease.start()
        #expect(source.starts == 0)
    }

    @Test func balancedStartStopStillWorks() async throws {
        try await pipeline.start()
        try await pipeline.start()
        pipeline.stop()
        #expect(source.stops == 0)
        pipeline.stop()
        #expect(source.stops == 1)
        pipeline.stop()                            // Extra stop is harmless.
        #expect(pipeline.activeUsers == 0)
    }
}
