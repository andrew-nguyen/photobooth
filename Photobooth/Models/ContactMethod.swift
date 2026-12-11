import Foundation

/// How a guest wants their strip delivered. Held in memory only to pre-fill
/// the compose sheet: never persisted, never logged. `description` is redacted
/// so accidental string interpolation cannot leak the value.
enum ContactMethod: Equatable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// A phone number, normalised to digits with an optional leading `+`.
    case text(phone: String)
    /// A trimmed email address.
    case email(address: String)

    var kind: ContactKind {
        switch self {
        case .text: .text
        case .email: .email
        }
    }

    /// The raw recipient for the compose sheet.
    var recipient: String {
        switch self {
        case .text(let phone): phone
        case .email(let address): address
        }
    }

    var description: String { "ContactMethod.\(kind.rawValue)(<redacted>)" }
    var debugDescription: String { description }
}

/// The segmented choice on the Send screen.
enum ContactKind: String, CaseIterable, Hashable, Identifiable, Sendable {
    case text
    case email

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Text"
        case .email: "Email"
        }
    }

    /// Placeholder for the single input field.
    var placeholder: String {
        switch self {
        case .text: "Phone number"
        case .email: "Email address"
        }
    }
}
