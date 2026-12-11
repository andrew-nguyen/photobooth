import Foundation

/// A key on the guest number pad.
enum PhonePadKey: Hashable, Sendable {
    case digit(Int)
    case plus
    case delete

    /// What VoiceOver reads.
    var accessibilityLabel: String {
        switch self {
        case .digit(let digit): "\(digit)"
        case .plus: "Plus"
        case .delete: "Delete"
        }
    }
}

/// Editing and display rules for the phone number typed on the in-app number pad. Pure.
///
/// The stored value is exactly what was typed: digits, with an optional single leading `+`.
/// Formatting is for display only, so the validator and compose sheet see plain digits.
enum PhoneEntry {
    /// `current` after pressing `key`. Ignores presses that would make an invalid entry
    /// (a `+` anywhere but first, digits past `maxLength`).
    static func applying(_ key: PhonePadKey, to current: String,
                         maxLength: Int = Constants.Guest.maxPhoneInputLength) -> String {
        switch key {
        case .delete:
            return String(current.dropLast())
        case .plus:
            return current.isEmpty ? "+" : current
        case .digit(let digit):
            guard (0...9).contains(digit), current.count < maxLength else { return current }
            return current + String(digit)
        }
    }

    /// A lightly grouped version for the field: `555 123 4567` for up to 10 digits without a `+`,
    /// otherwise `+` and the digits in groups of three. Never changes which characters were typed.
    static func displayText(for entry: String) -> String {
        let hasPlus = entry.hasPrefix("+")
        let digits = Array(hasPlus ? String(entry.dropFirst()) : entry)
        let groups: [Int] = !hasPlus && digits.count <= 10 ? [3, 3, 4] : Array(repeating: 3, count: digits.count)
        var parts: [String] = []
        var index = 0
        for size in groups where index < digits.count {
            let end = min(index + size, digits.count)
            parts.append(String(digits[index..<end]))
            index = end
        }
        if index < digits.count { parts.append(String(digits[index...])) }
        let grouped = parts.joined(separator: " ")
        return hasPlus ? "+" + grouped : grouped
    }

    /// VoiceOver reads the number digit by digit.
    static func accessibilityValue(for entry: String) -> String {
        entry.map { $0 == "+" ? "plus" : String($0) }.joined(separator: " ")
    }
}
