import MessageUI
import UIKit

/// Whether this iPad can open the Mail / Messages compose sheets.
/// In the simulator these are always `false`; the UI shows a plain alert instead.
protocol ComposeAvailability: Sendable {
    var canSendMail: Bool { get }
    var canSendText: Bool { get }
    var canSendTextAttachments: Bool { get }
}

extension ComposeAvailability {
    /// Whether a compose sheet can be shown for `kind` (texts need attachment support for the strip).
    func canCompose(_ kind: ContactKind) -> Bool {
        switch kind {
        case .email: canSendMail
        case .text: canSendText && canSendTextAttachments
        }
    }

    /// Plain-language reason `kind` is unavailable, or `nil` when it is available.
    func unavailableMessage(for kind: ContactKind) -> String? {
        guard !canCompose(kind) else { return nil }
        switch kind {
        case .email: return "This iPad can't send email right now. Choose Text or tap Skip."
        case .text: return "This iPad can't send text messages with photos right now. Choose Email or tap Skip."
        }
    }
}

/// Live `ComposeAvailability` from MessageUI.
struct SystemComposeAvailability: ComposeAvailability {
    var canSendMail: Bool { MFMailComposeViewController.canSendMail() }
    var canSendText: Bool { MFMessageComposeViewController.canSendText() }
    var canSendTextAttachments: Bool { MFMessageComposeViewController.canSendAttachments() }
}

/// Everything a compose sheet needs. In memory only; `description` hides the recipient.
struct ComposeRequest: Identifiable, Equatable, CustomStringConvertible {
    let id = UUID()
    let method: ContactMethod
    let subject: String
    let body: String
    /// The strip as JPEG.
    let attachment: Data

    var description: String { "ComposeRequest(\(method.kind.rawValue), \(attachment.count) bytes)" }

    /// Builds the request around an already-encoded strip (see `encodeStrip(_:)`); `nil` (logged)
    /// if there is no attachment.
    static func make(method: ContactMethod, eventName: String, attachment: Data?) -> ComposeRequest? {
        guard let attachment, !attachment.isEmpty else {
            AppLog.compose.error("No strip attachment for compose")
            return nil
        }
        let text = "Your photos from \(eventName)"
        return ComposeRequest(method: method, subject: text, body: text, attachment: attachment)
    }

    /// The strip as JPEG. Slow for a full-size strip: call it off the main actor.
    nonisolated static func encodeStrip(_ strip: UIImage) -> Data? {
        let jpeg = strip.jpegData(compressionQuality: Constants.Strip.jpegQuality)
        if jpeg == nil { AppLog.compose.error("Strip JPEG encoding failed") }
        return jpeg
    }

    static func == (lhs: ComposeRequest, rhs: ComposeRequest) -> Bool { lhs.id == rhs.id }
}

/// How a compose sheet ended.
enum ComposeOutcome: Equatable, Sendable {
    case sent
    /// Includes "saved as draft" for mail.
    case cancelled
    case failed
}
