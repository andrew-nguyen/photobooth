import Foundation
import Testing
@testable import Photobooth

struct SessionConfigTests {
    private func config(event: String = "Anna's Party", album: String = "Anna's Party",
                        photos: Int = 3, countdown: Int = 5) -> SessionConfig {
        SessionConfig(eventName: event, albumName: album, photoCount: photos,
                      countdownSeconds: countdown, backdropID: "christmas-snow")
    }

    @Test func defaultsMatchSpec() {
        let config = SessionConfig()
        #expect(config.photoCount == 3)
        #expect(config.countdownSeconds == 5)
    }

    @Test func validConfigHasNoErrors() throws {
        let value = config()
        #expect(value.validationErrors.isEmpty)
        #expect(try value.validated() == value)
    }

    @Test func blankNamesAreRejected() {
        let errors = config(event: "  ", album: "\n").validationErrors
        #expect(errors == [.emptyEventName, .emptyAlbumName])
        #expect(throws: SessionConfigValidationFailure(errors: [.emptyEventName, .emptyAlbumName])) {
            try config(event: " ", album: "").validated()
        }
    }

    @Test func missingBackdropIsRejected() {
        var value = config()
        value.backdropID = ""
        #expect(value.validationErrors == [.missingBackdrop])
    }

    @Test func validatedTrimsNames() throws {
        let result = try config(event: "  Gala ", album: " Gala 2026 ").validated()
        #expect(result.eventName == "Gala")
        #expect(result.albumName == "Gala 2026")
    }

    @Test(arguments: [(0, 1), (1, 1), (4, 4), (6, 6), (9, 6), (-3, 1)])
    func photoCountIsClamped(input: Int, expected: Int) throws {
        #expect(try config(photos: input).validated().photoCount == expected)
    }

    @Test(arguments: [(0, 1), (1, 1), (7, 7), (10, 10), (11, 10)])
    func countdownIsClamped(input: Int, expected: Int) throws {
        #expect(try config(countdown: input).validated().countdownSeconds == expected)
    }

    @Test func duplicateGetsNewIdAndTodaysDate() {
        let original = config()
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let copy = original.duplicatedForNewSession(now: now)
        #expect(copy.id != original.id)
        #expect(copy.eventDate == now)
        #expect(copy.createdAt == now)
        #expect(copy.eventName == original.eventName)
        #expect(copy.backdropID == original.backdropID)
    }

    @Test func codableRoundTrip() throws {
        let original = config()
        let data = try JSONEncoder.sessionStore.encode(original)
        #expect(try JSONDecoder.sessionStore.decode(SessionConfig.self, from: data) == original)
    }

    @Test func validationErrorsHaveMessages() {
        for error in SessionConfigValidationError.allCases {
            #expect(!error.userMessage.isEmpty)
        }
    }
}

struct ContactMethodTests {
    @Test func descriptionNeverContainsTheContact() {
        let phone = ContactMethod.text(phone: "+15551234567")
        let email = ContactMethod.email(address: "guest@example.com")
        #expect(!"\(phone)".contains("555"))
        #expect(!String(reflecting: email).contains("example"))
        #expect(phone.recipient == "+15551234567")
        #expect(email.kind == .email)
    }

    @Test func filterMatchesCategories() {
        let holiday = Backdrop(id: "a", name: "A", category: .holidays, source: .bundled(fileName: "a.jpg"))
        let mine = Backdrop(id: "b", name: "B", category: .custom, source: .imported(fileName: "b.jpg"))
        #expect(BackdropFilter.all.matches(holiday) && BackdropFilter.all.matches(mine))
        #expect(BackdropFilter.holidays.matches(holiday) && !BackdropFilter.holidays.matches(mine))
        #expect(BackdropFilter.mine.matches(mine) && !BackdropFilter.mine.matches(holiday))
        #expect(mine.isDeletable && !holiday.isDeletable && !Backdrop.builtInFallback.isDeletable)
    }
}
