import Testing
@testable import Photobooth

struct ContactValidatorTests {
    let validator = ContactValidator()

    @Test(arguments: [
        ("555-1234", "5551234"),
        ("(415) 555-0123", "4155550123"),
        ("+44 20 7946 0958", "+442079460958"),
        ("+1.415.555.0123", "+14155550123"),
        ("  123456789012345 ", "123456789012345"),
    ])
    func acceptsPhones(input: String, normalized: String) {
        #expect(validator.normalizedPhone(input) == normalized)
        #expect(validator.contact(from: input, kind: .text) == .text(phone: normalized))
    }

    @Test(arguments: ["", "123456", "1234567890123456", "555-CALL-NOW", "++15551234", "15+551234", "+"])
    func rejectsPhones(input: String) {
        #expect(validator.normalizedPhone(input) == nil)
        #expect(!validator.isValid(input, kind: .text))
    }

    @Test(arguments: ["guest@example.com", "first.last+tag@sub.example.co.uk", " a@b.io ", "x_y-z@mail-host.org"])
    func acceptsEmails(input: String) {
        #expect(validator.isValidEmail(input))
        #expect(validator.contact(from: input, kind: .email) == .email(address: input.trimmed))
    }

    @Test(arguments: ["", "plain", "@example.com", "guest@", "guest@example", "guest@@example.com",
                      "gu est@example.com", "guest@example..com", ".guest@example.com", "guest@-example.com",
                      "guest@example.c", "guest@example.c0m"])
    func rejectsEmails(input: String) {
        #expect(!validator.isValidEmail(input))
    }

    @Test func kindMatters() {
        #expect(!validator.isValid("guest@example.com", kind: .text))
        #expect(!validator.isValid("5551234567", kind: .email))
    }
}
