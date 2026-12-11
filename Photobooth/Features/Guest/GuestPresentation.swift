import UIKit

/// Which guest screen is on show. Derived from `GuestFlowState`, it is the identity the view
/// animates between: countdown ticks keep the same screen (only the number animates), while
/// each captured shot is a new screen so its flash runs again.
enum GuestScreen: Hashable {
    case attract
    case countdown
    case captured(shot: Int)
    case composing
    case review
    case choosing
    case send
    case done

    init(_ state: GuestFlowState) {
        switch state {
        case .attract: self = .attract
        case .countdown: self = .countdown
        case .captured(let shot, _, _): self = .captured(shot: shot)
        case .composing: self = .composing
        case .review: self = .review
        case .choosing: self = .choosing
        case .send: self = .send
        case .done: self = .done
        }
    }

    /// Whether the live camera preview is the background (kept mounted through a capture run).
    var showsLivePreview: Bool {
        switch self {
        case .attract, .countdown, .captured: true
        case .composing, .review, .choosing, .send, .done: false
        }
    }
}

/// Every guest-facing sentence, so copy is consistent and easy to tweak.
enum GuestCopy {
    static let startButton = "Start"
    static let startHint = "Starts the countdown for your photos"
    static let startUnavailableHint = "Unavailable until the camera is working again"
    static let phonePadLabel = "Number pad"
    static let emptyField = "Empty"
    static let composing = "Making your strip…"
    static let reviewTitle = "Looking good!"
    static let carouselTitle = "Tap the strip you like"
    static let stripOptionHint = "Shows this strip larger so you can confirm it"
    static let confirmStripTitle = "This one?"
    static let confirmStripButton = "Use this strip"
    static let confirmStripHint = "Saves this strip and moves on to sending it"
    static let backToStripsButton = "Back"
    static let backToStripsHint = "Returns to the other strips"

    static func stripOption(index: Int, total: Int) -> String {
        "Photo strip, background \(index) of \(total)"
    }
    static let sendButton = "Send"
    static let sendHint = "Choose how to get your photo strip"
    static let retakeButton = "Retake"
    static let retakeHint = "Takes the whole set again. You can retake once."
    static let sendTitle = "Where should we send it?"
    static let sendSubmit = "Send"
    static let sendSubmitHint = "Opens a message with your photo strip attached"
    static let cancelShootButton = "Cancel"
    static let cancelShootHint = "Stops the photos and goes back to the start. Nothing is saved."
    static let skipButton = "Skip"
    static let skipHint = "Finishes without sending. Your photos are still kept for the host."
    static let contactChoiceLabel = "Send by"
    static let doneTitle = "Thanks!"
    static let doneSubtitle = "Get ready for the next guest."
    static let errorTitle = "Oops!"
    static let alertTitle = "Can't send that way"
    static let okButton = "OK"
    static let saveFailedTitle = "Photos weren't saved"
    static let dismissBanner = "Dismiss"
    static let livePreview = "Live camera preview"
    static let stripLabel = "Your photo strip"
    static let frozenPhotoLabel = "The photo just taken"

    static func photoProgress(shot: Int, total: Int) -> String {
        "Photo \(shot) of \(total)"
    }

    static func attractPrompt(photoCount: Int) -> String {
        photoCount == 1 ? "Strike a pose! We'll take 1 photo." : "Strike a pose! We'll take \(photoCount) photos."
    }

    static func countdownAccessibility(seconds: Int, shot: Int, total: Int) -> String {
        "\(seconds). \(photoProgress(shot: shot, total: total))"
    }

    /// Banner text for a save status; `nil` when there is nothing to warn about.
    static func saveBanner(for status: SaveStatus) -> String? {
        guard case .failed(let message) = status else { return nil }
        return message
    }
}

/// How the single contact field on the Send screen is configured for each choice.
///
/// Text uses the app's own large number pad (the system `.phonePad` is a tiny floating keypad on
/// iPad), so its field is display-only and never brings up a system keyboard. Email uses the
/// system email keyboard. Deliberately sets no `textContentType`: on a shared kiosk, a phone/email
/// content type would make AutoFill offer the iPad owner's own number or address to every guest.
/// Autocorrection and capitalisation are off so contact details are typed exactly as entered.
struct GuestContactFieldConfiguration: Equatable {
    /// True for Text: show `GuestNumberPad` and a non-focusable field.
    let usesInAppNumberPad: Bool
    /// System keyboard for the editable field (Email only).
    let keyboardType: UIKeyboardType
    let systemImage: String
    let placeholder: String
    let accessibilityLabel: String
    let autocorrectionDisabled = true
    let autocapitalization = UITextAutocapitalizationType.none

    init(kind: ContactKind) {
        placeholder = kind.placeholder
        accessibilityLabel = kind.placeholder
        switch kind {
        case .text:
            usesInAppNumberPad = true
            keyboardType = .numberPad
            systemImage = "message.fill"
        case .email:
            usesInAppNumberPad = false
            keyboardType = .emailAddress
            systemImage = "envelope.fill"
        }
    }
}
