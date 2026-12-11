import Foundation
import Testing
@testable import Photobooth

/// Background sets, caption font and multi-line titles on `SessionConfig`.
struct SessionStripOptionsTests {
    @Test func singleBackdropInitMakesASetOfOne() {
        let config = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "snow")
        #expect(config.backdropIDs == ["snow"])
        #expect(config.backdropID == "snow")
        #expect(config.captionFont == .system)
    }

    @Test func firstBackdropIsTheDefault() {
        let config = SessionConfig(eventName: "Gala", albumName: "Gala", backdropIDs: ["roses", "snow"])
        #expect(config.backdropID == "roses")
    }

    @Test func validatedDropsBlankAndRepeatedBackdropsKeepingOrder() throws {
        let config = SessionConfig(eventName: "Gala", albumName: "Gala", backdropIDs: [" roses ", "", "snow", "roses"])
        #expect(try config.validated().backdropIDs == ["roses", "snow"])
    }

    @Test func emptyBackdropSetIsRejected() {
        let config = SessionConfig(eventName: "Gala", albumName: "Gala", backdropIDs: [" ", ""])
        #expect(config.validationErrors == [.missingBackdrop])
    }

    @Test func titleLinesAreTrimmedAndBlankLinesDropped() throws {
        let config = SessionConfig(eventName: "  Maya's 30th \n\n Birthday Bash\n", albumName: "Maya")
        #expect(config.titleLines == ["Maya's 30th", "Birthday Bash"])
        #expect(config.eventNameSingleLine == "Maya's 30th Birthday Bash")
        #expect(try config.validated().eventName == "Maya's 30th\nBirthday Bash")
    }

    @Test func titleOfOnlyLineBreaksIsRejected() {
        let config = SessionConfig(eventName: "\n \n", albumName: "Gala")
        #expect(config.validationErrors == [.emptyEventName])
    }

    @Test func roundTripKeepsSetAndFont() throws {
        let original = SessionConfig(eventName: "A\nB", albumName: "A B", backdropIDs: ["roses", "snow"], captionFont: .didot)
        let data = try JSONEncoder.sessionStore.encode(original)
        #expect(try JSONDecoder.sessionStore.decode(SessionConfig.self, from: data) == original)
    }

    @Test func sessionSavedBeforeSetsAndFontsStillLoads() throws {
        let original = SessionConfig(eventName: "Gala", albumName: "Gala", backdropID: "snow")
        let encoded = try JSONEncoder.sessionStore.encode(original)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["backdropIDs"] = nil
        object["captionFont"] = nil
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder.sessionStore.decode(SessionConfig.self, from: legacy)
        #expect(decoded.backdropIDs == ["snow"])
        #expect(decoded.captionFont == .system)
    }

    @Test func unknownFontFallsBackToStandard() throws {
        let encoded = try JSONEncoder.sessionStore.encode(SessionConfig(eventName: "Gala", albumName: "Gala"))
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["captionFont"] = "comic-sans"
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder.sessionStore.decode(SessionConfig.self, from: data).captionFont == .system)
    }

    @Test(arguments: CaptionFont.allCases)
    func everyFontResolvesToARealFace(font: CaptionFont) {
        #expect(!font.displayName.isEmpty)
        #expect(font.titleFont(size: 84).pointSize == 84)
        #expect(font.dateFont(size: 52).pointSize == 52)
        if font != .system {
            #expect(font.titleFont(size: 84).fontName != CaptionFont.system.titleFont(size: 84).fontName)
        }
    }
}
