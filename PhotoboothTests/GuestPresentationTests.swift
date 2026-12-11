import Testing
import UIKit
@testable import Photobooth

struct GuestPresentationTests {
    private let photo = FakePhotoCapturer.solidImage(size: CGSize(width: 3, height: 4), color: .red)
    private var set: CapturedSet { CapturedSet(photos: [photo], strip: photo) }

    @Test func screenFollowsState() {
        #expect(GuestScreen(.attract) == .attract)
        #expect(GuestScreen(.countdown(shot: 1, total: 3, secondsRemaining: 2)) == .countdown)
        #expect(GuestScreen(.captured(shot: 2, total: 3, photo: photo)) == .captured(shot: 2))
        #expect(GuestScreen(.composing) == .composing)
        #expect(GuestScreen(.review(set)) == .review)
        #expect(GuestScreen(.send(set)) == .send)
        #expect(GuestScreen(.done) == .done)
    }

    @Test func countdownTicksKeepTheSameScreenSoOnlyTheNumberAnimates() {
        let first = GuestScreen(.countdown(shot: 1, total: 3, secondsRemaining: 5))
        let next = GuestScreen(.countdown(shot: 2, total: 3, secondsRemaining: 1))
        #expect(first == next)
    }

    @Test func everyCapturedShotIsANewScreenSoTheFlashReplays() {
        #expect(GuestScreen(.captured(shot: 1, total: 3, photo: photo))
            != GuestScreen(.captured(shot: 2, total: 3, photo: photo)))
    }

    @Test func livePreviewOnlyBehindAttractAndCapture() {
        let live: [GuestScreen] = [.attract, .countdown, .captured(shot: 1)]
        let still: [GuestScreen] = [.composing, .review, .send, .done]
        #expect(live.allSatisfy { $0.showsLivePreview })
        #expect(still.allSatisfy { !$0.showsLivePreview })
    }

    @Test func copyFormatsProgressAndPrompt() {
        #expect(GuestCopy.photoProgress(shot: 2, total: 4) == "Photo 2 of 4")
        #expect(GuestCopy.attractPrompt(photoCount: 1).contains("1 photo."))
        #expect(GuestCopy.attractPrompt(photoCount: 3).contains("3 photos."))
        #expect(GuestCopy.countdownAccessibility(seconds: 3, shot: 1, total: 2) == "3. Photo 1 of 2")
    }

    @Test func saveBannerOnlyForFailures() {
        #expect(GuestCopy.saveBanner(for: .idle) == nil)
        #expect(GuestCopy.saveBanner(for: .saving) == nil)
        #expect(GuestCopy.saveBanner(for: .saved) == nil)
        #expect(GuestCopy.saveBanner(for: .failed(message: "Nope")) == "Nope")
    }

    @Test func contactFieldUsesMatchingKeyboardWithoutAutoFillOrCorrection() {
        let text = GuestContactFieldConfiguration(kind: .text)
        #expect(text.usesInAppNumberPad)          // Never the tiny system .phonePad on iPad.
        #expect(text.keyboardType != .phonePad)
        #expect(text.placeholder == ContactKind.text.placeholder)

        let email = GuestContactFieldConfiguration(kind: .email)
        #expect(!email.usesInAppNumberPad)
        #expect(email.keyboardType == .emailAddress)
        #expect(email.accessibilityLabel == ContactKind.email.placeholder)

        // No phone/email content type (so AutoFill can't offer the iPad owner's details), and the
        // text is taken exactly as typed.
        for field in [text, email] {
            #expect(field.autocorrectionDisabled)
            #expect(field.autocapitalization == .none)
        }
    }

    @Test func primaryActionsMeetTheTouchTargetMinimum() {
        #expect(GuestStyle.Size.actionHeight >= Constants.Guest.minPrimaryTouchTarget)
        #expect(GuestStyle.Size.startButtonHeight >= Constants.Guest.minPrimaryTouchTarget)
        #expect(GuestStyle.Size.textFieldHeight >= Constants.Guest.minPrimaryTouchTarget)
        #expect(GuestStyle.Layout.reservedCorner >= Constants.Admin.hotZoneSize)
    }
}
