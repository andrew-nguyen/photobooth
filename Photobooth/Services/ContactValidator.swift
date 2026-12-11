import Foundation

/// Checks what a guest typed on the Send screen. Pure; never logs its input.
struct ContactValidator: Sendable {
    static let phoneDigitRange = 7...15
    /// Formatting characters people commonly type in phone numbers.
    private static let phoneFormatting = CharacterSet(charactersIn: " -().\u{00A0}/")

    /// Returns the validated contact for `input`, or `nil` if it is not acceptable for `kind`.
    func contact(from input: String, kind: ContactKind) -> ContactMethod? {
        switch kind {
        case .text: normalizedPhone(input).map(ContactMethod.text(phone:))
        case .email: isValidEmail(input) ? .email(address: input.trimmed) : nil
        }
    }

    /// Convenience for enabling the Send button.
    func isValid(_ input: String, kind: ContactKind) -> Bool {
        contact(from: input, kind: kind) != nil
    }

    /// Strips spaces, dashes, dots, slashes and parentheses; accepts 7–15 digits
    /// with an optional single leading `+`. Returns the normalised number.
    func normalizedPhone(_ input: String) -> String? {
        let stripped = input.trimmed.unicodeScalars
            .filter { !Self.phoneFormatting.contains($0) }
            .map(String.init)
            .joined()
        let hasPlus = stripped.hasPrefix("+")
        let digits = hasPlus ? String(stripped.dropFirst()) : stripped
        guard Self.phoneDigitRange.contains(digits.count),
              digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return hasPlus ? "+" + digits : digits
    }

    /// Practical email syntax check: one `@`, a non-empty local part, and a dotted
    /// domain whose last label is at least two letters. No spaces or consecutive dots.
    func isValidEmail(_ input: String) -> Bool {
        let value = input.trimmed
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !value.contains(".."), !value.contains(where: \.isWhitespace) else { return false }
        return isValidLocalPart(parts[0]) && isValidDomain(parts[1])
    }

    private func isValidLocalPart(_ local: Substring) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "!#$%&'*+/=?^_`{|}~.-"))
        return !local.isEmpty && !local.hasPrefix(".") && !local.hasSuffix(".")
            && local.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
    }

    private func isValidDomain(_ domain: Substring) -> Bool {
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, tld.count >= 2, tld.allSatisfy(\.isLetter) else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}
