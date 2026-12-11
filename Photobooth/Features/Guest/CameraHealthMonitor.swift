import Foundation
import Observation

/// Whether the guest screen's camera can take photos right now.
enum CameraHealth: Equatable {
    /// Just (re)started; no frame yet, within the grace period. Start stays disabled, no message.
    case starting
    /// Frames are arriving.
    case ready
    /// The camera failed to start or stopped sending frames. Plain-language message for the Attract screen.
    case problem(String)

    var isReady: Bool { self == .ready }

    var problemMessage: String? {
        guard case .problem(let message) = self else { return nil }
        return message
    }
}

/// Keeps the guest screen's camera honest: starts it, watches that frames keep arriving, and
/// retries automatically (and on demand, e.g. when the app returns to the foreground) while
/// there is a problem, so a guest is never sent into a countdown that can only end in an error.
@MainActor
@Observable
final class CameraHealthMonitor {
    static let noFramesMessage = "The camera isn't sending a picture right now. Trying again…"
    static let retrySuffix = " Trying again automatically."

    private(set) var health: CameraHealth = .starting

    @ObservationIgnored private let start: () async throws -> Void
    @ObservationIgnored private let frameAge: () -> TimeInterval?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private var lastStartAttempt: Date
    @ObservationIgnored private var startError: String?

    init(
        start: @escaping () async throws -> Void,
        frameAge: @escaping () -> TimeInterval?,
        now: @escaping () -> Date = Date.init,
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.start = start
        self.frameAge = frameAge
        self.now = now
        self.sleep = sleep
        self.lastStartAttempt = now()
    }

    /// The pure rule: a start error wins; otherwise a fresh frame means ready; otherwise give a new
    /// start a short grace period before calling it a problem.
    static func assess(startError: String?, frameAge: TimeInterval?, secondsSinceStart: TimeInterval) -> CameraHealth {
        if let startError { return .problem(startError + retrySuffix) }
        if let frameAge, frameAge <= Constants.Camera.staleFrameAge { return .ready }
        if secondsSinceStart < Constants.Camera.startGracePeriod { return .starting }
        return .problem(noFramesMessage)
    }

    /// (Re)starts the camera and re-assesses.
    func attemptStart() async {
        lastStartAttempt = now()
        do {
            try await start()
            startError = nil
        } catch {
            AppLog.camera.error("Guest camera start failed: \(error.localizedDescription, privacy: .public)")
            startError = (error as? UserFacingError)?.userMessage ?? "The camera could not be started."
        }
        evaluate()
    }

    /// Re-reads the frame age and updates `health`.
    func evaluate() {
        let next = Self.assess(startError: startError, frameAge: frameAge(),
                               secondsSinceStart: now().timeIntervalSince(lastStartAttempt))
        if next != health {
            if case .problem = next { AppLog.camera.notice("Guest camera not ready; retrying automatically") }
            health = next
        }
    }

    /// Starts the camera, then checks every `Constants.Camera.healthCheckInterval`, retrying every
    /// `Constants.Camera.retryInterval` while there is a problem. Runs until the task is cancelled.
    func run() async {
        await attemptStart()
        while !Task.isCancelled {
            do { try await sleep(Constants.Camera.healthCheckInterval) } catch { return }
            evaluate()
            if case .problem = health, now().timeIntervalSince(lastStartAttempt) >= Constants.Camera.retryInterval {
                await attemptStart()
            }
        }
    }
}
