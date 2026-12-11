import CoreImage
import Foundation

/// One video frame from a `FrameSource`.
struct SourceFrame: @unchecked Sendable {
    /// Upright and **not** mirrored. Extent origin may be non-zero; use `image.extent`.
    let image: CIImage
    let timestamp: TimeInterval
}

/// Camera access as the UI needs to explain it.
enum CameraPermission: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
    /// No usable camera on this device.
    case unavailable

    var isUsable: Bool { self == .authorized }

    /// Plain-language explanation when the camera cannot be used, `nil` when it can.
    var userMessage: String? {
        switch self {
        case .authorized: nil
        case .notDetermined: "Photobooth needs permission to use the camera."
        case .denied: "Camera access is turned off. Open Settings and allow Photobooth to use the camera."
        case .restricted: "Camera access is restricted on this iPad (Screen Time or device management)."
        case .unavailable: "No front camera was found on this iPad."
        }
    }
}

enum FrameSourceError: Error, UserFacingError {
    case permissionDenied(CameraPermission)
    case configurationFailed(String)

    var userMessage: String {
        switch self {
        case .permissionDenied(let permission): permission.userMessage ?? "The camera could not be used."
        case .configurationFailed: "The camera could not be started. Please try again."
        }
    }
}

/// Delivers live frames. Implementations call `onFrame` on their own background queue.
protocol FrameSource: AnyObject {
    /// `true` for the illustrated stand-in used in the simulator.
    var isSimulated: Bool { get }
    /// Called for every frame, on a background queue. Set before `start()`.
    var onFrame: (@Sendable (SourceFrame) -> Void)? { get set }

    /// Current permission without prompting.
    func permission() async -> CameraPermission
    /// Prompts if needed and returns the resulting permission.
    func requestPermission() async -> CameraPermission
    /// Starts delivering frames. Throws if permission is missing or the device cannot be configured.
    func start() async throws
    /// Stops delivering frames. Safe to call when not running.
    func stop()
}
