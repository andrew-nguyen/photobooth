import UIKit

/// Where the guest is in their turn.
///
/// `attract → countdown(shot i of N) → captured (flash + freeze) → … → composing → review → send → done → attract`
///
/// With more than one session background, `choosing` replaces `review`: the guest taps the strip
/// they like, the full-size strip is composed (`composing` again, briefly), then `send`.
enum GuestFlowState: Equatable {
    /// Live preview, event name, big Start button.
    case attract
    /// Big number over the live preview; "Photo `shot` of `total`". `secondsRemaining` counts down to 1.
    case countdown(shot: Int, total: Int, secondsRemaining: Int)
    /// The shot was just taken: show the white flash, play the shutter, freeze `photo` for ~1 s.
    case captured(shot: Int, total: Int, photo: UIImage)
    /// Building the strip.
    case composing
    /// The finished strip with Send and (if `canRetake`) Retake.
    case review(CapturedSet)
    /// A carousel of the strip on each session background, and (if `canRetake`) Retake.
    case choosing(StripChoices)
    /// Text / Email choice, one input, Send and Skip.
    case send(CapturedSet)
    /// "Thanks!"; returns to `.attract` automatically after 5 s.
    case done

    /// Whether a countdown or capture sequence is running (idle reset is suspended).
    var isCapturing: Bool {
        switch self {
        case .countdown, .captured, .composing: true
        default: false
        }
    }

    /// The set on screen in review/send, if any.
    var capturedSet: CapturedSet? {
        switch self {
        case .review(let set), .send(let set): set
        default: nil
        }
    }
}

/// What `GuestFlowModel` needs from the outside world. Inject fakes and an instant `sleep` in tests.
struct GuestFlowDependencies {
    var capturer: any PhotoCapturer
    var stripComposer: any StripComposing
    var photoSaver: any PhotoLibrarySaver
    var composeAvailability: any ComposeAvailability
    var contactValidator = ContactValidator()
    /// The strip background for a session's backdrop id (`nil` → the composer's built-in gradient).
    var stripBackground: @MainActor (String) -> UIImage? = { _ in nil }
    /// How that background is fitted to the strip.
    var stripBackgroundFit: @MainActor (String) -> BackdropFit = { _ in .fill }
    /// Current time; drives the idle timeout.
    var now: @MainActor () -> Date = Date.init
    /// Waits for a duration; throws `CancellationError` when the flow is reset.
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
}

/// The save state of the current set, for the non-blocking banner.
enum SaveStatus: Equatable {
    case idle
    case saving
    case saved
    /// Plain-language message for the banner. The guest flow carries on regardless.
    case failed(message: String)
}
