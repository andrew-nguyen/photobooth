import CoreGraphics
import Foundation

/// Every tunable in the app lives here, grouped by feature.
enum Constants {
    /// Bundle identifier used for the logging subsystem and Keychain service names.
    static let bundleID = "com.photobooth.app"

    enum Session {
        static let photoCountRange = 1...6
        static let defaultPhotoCount = 3
        static let countdownRange = 1...10
        static let defaultCountdownSeconds = 5
        /// Maximum number of past sessions kept in the "Recent sessions" list.
        static let maxRecentSessions = 10
        static let storeFileName = "sessions.json"
    }

    enum Guest {
        /// Retakes of the whole set allowed per guest turn.
        static let retakesPerTurn = 1
        /// Length of one countdown step.
        static let countdownTick: Duration = .seconds(1)
        /// How long the captured shot stays frozen on screen after the flash.
        static let freezeDuration: Duration = .seconds(1)
        /// Done screen auto-returns to Attract after this long.
        static let doneDisplayDuration: Duration = .seconds(5)
        /// No touch for this long on a non-attract screen returns to Attract.
        static let idleTimeout: TimeInterval = 60
        /// How often the idle monitor checks for inactivity.
        static let idleCheckInterval: Duration = .seconds(1)
        /// Minimum size of primary touch targets, in points.
        static let minPrimaryTouchTarget: CGFloat = 88
        /// Longest phone entry on the number pad: an optional `+` plus the validator's maximum digits.
        static let maxPhoneInputLength = ContactValidator.phoneDigitRange.upperBound + 1
    }

    enum Admin {
        /// Size of the invisible top-left hot zone, in points.
        static let hotZoneSize: CGFloat = 88
        /// Hold duration on the hot zone that opens the PIN pad.
        static let holdDuration: TimeInterval = 3
        /// How far a finger may drift during the hold before it stops counting, in points.
        static let holdMovementTolerance: CGFloat = 24
        static let maxPINAttempts = 5
        static let lockoutDuration: TimeInterval = 30
        /// Diameter of one PIN pad key, in points.
        static let pinKeySize: CGFloat = 96
        static let pinKeySpacing: CGFloat = 24
        static let pinDotSize: CGFloat = 22
        static let pinDotSpacing: CGFloat = 24
        /// Horizontal travel of the wrong-PIN shake, in points.
        static let shakeDistance: CGFloat = 16
        /// Back-and-forth movements in one shake.
        static let shakeOscillations: CGFloat = 3
        static let shakeDuration: TimeInterval = 0.45
        /// How often the lockout countdown label refreshes.
        static let lockoutTick: TimeInterval = 1
        /// UserDefaults keys for the persisted gate lockout (attempt count and wall-clock deadline).
        static let lockoutAttemptsKey = "admin.gate.failedAttempts"
        static let lockoutUntilKey = "admin.gate.lockedUntil"
        /// Setup left open over a running session with no touch for this long returns to guests (unsaved).
        static let setupIdleTimeout: TimeInterval = 5 * 60
        /// The PIN pad over the guest flow closes after this long without input.
        static let gateIdleTimeout: TimeInterval = Guest.idleTimeout
        /// How often the admin idle monitor checks.
        static let idleCheckInterval: Duration = .seconds(1)
        /// What the admin must type to confirm "Reset Photobooth".
        static let resetConfirmationPhrase = "RESET"
    }

    enum Setup {
        /// Top previews band height as a fraction of the screen height, clamped to the range below.
        static let previewBandHeightFraction: CGFloat = 0.3
        static let previewBandHeightRange: ClosedRange<CGFloat> = 220...400
        /// Wait after the last keystroke before re-rendering the strip preview.
        static let stripPreviewDebounce: Duration = .milliseconds(300)
        /// Long side of the downscaled strip preview image, in pixels.
        static let stripPreviewMaxPixelSize: CGFloat = 1400
        /// Long side of the strip preview when it is opened full screen, sharp enough to read the caption.
        static let stripZoomMaxPixelSize: CGFloat = 2800
        /// Long side of backdrop thumbnails and placeholder frames, in pixels.
        static let thumbnailMaxPixelSize = 480
        static let thumbnailCacheCountLimit = 80
        /// Strip-preview background decodes kept in memory (they are large).
        static let stripBackgroundCacheCountLimit = 6
        /// Shown in the strip preview until an event name is typed.
        static let placeholderEventName = "Your Event Name"

        // Layout
        static let screenPadding: CGFloat = 28
        static let sectionSpacing: CGFloat = 24
        static let cardPadding: CGFloat = 24
        static let cardCornerRadius: CGFloat = 22
        static let fieldSpacing: CGFloat = 20
        static let fieldMinHeight: CGFloat = 56
        static let fieldCornerRadius: CGFloat = 14
        static let stepperButtonSize: CGFloat = 56
        static let startButtonHeight: CGFloat = 72
        static let backdropTileMinWidth: CGFloat = 150
        static let backdropTileSpacing: CGFloat = 16
        static let backdropTileCornerRadius: CGFloat = 16
        static let selectionRingWidth: CGFloat = 4
        static let chipMinHeight: CGFloat = 44
        static let previewCornerRadius: CGFloat = 16
    }

    enum PIN {
        static let length = 4
        static let saltLength = 16
        static let keychainService = "com.photobooth.app.pin"
        static let keychainAccount = "admin-pin"
    }

    enum Camera {
        /// Preferred capture size (sensor-native landscape, before rotation to portrait).
        static let preferredWidth = 1920
        static let preferredHeight = 1080
        static let previewFramesPerSecond = 30
        /// A still is refused if the newest frame is older than this (camera stalled or stopped).
        static let maxStillFrameAge: TimeInterval = 0.5
        /// The Attract screen calls the camera "not sending pictures" once the newest frame is this old.
        static let staleFrameAge: TimeInterval = 2
        /// How long after (re)starting the camera to wait for a first frame before calling it a problem.
        static let startGracePeriod: TimeInterval = 3
        /// How often the guest screen checks camera health.
        static let healthCheckInterval: Duration = .seconds(1)
        /// Wait between automatic restart attempts while the camera has a problem.
        static let retryInterval: TimeInterval = 3
    }

    enum Simulator {
        /// Size of the simulated camera frame (upright portrait, 9:16 like the rotated real camera).
        static let frameWidth = 1080
        static let frameHeight = 1920
        static let framesPerSecond = 15.0
        /// Horizontal sway of the sample person, in pixels.
        static let swayAmplitude: CGFloat = 40
        /// Maximum tilt of the sample person, in radians.
        static let swayTilt: CGFloat = 0.035
        /// Seconds per full sway cycle.
        static let swayPeriod: Double = 4
    }

    enum Compositing {
        /// Output aspect ratio (width / height) for every photo: 3:4 portrait.
        static let photoAspectRatio: CGFloat = 3.0 / 4.0
    }

    /// The strip: the chosen backdrop aspect-filled across the whole canvas, photos on top, and the
    /// caption (title and date) drawn straight onto the artwork below the last photo. Margins are generous so the artwork reads as a frame around the photos.
    enum Strip {
        static let frameWidth: CGFloat = 840
        static let sideMargin: CGFloat = 170
        /// Taller than the sides: the backdrops have their richest detail at the top.
        static let topMargin: CGFloat = 320
        static let frameSpacing: CGFloat = 90
        /// Gap between the last photo and the caption area.
        static let footerGap: CGFloat = 90
        /// Height of the caption area for a one-line title.
        static let footerHeight: CGFloat = 300
        /// Extra caption height (and strip height) for each title line after the first.
        static let titleLineHeight: CGFloat = 100
        static let maxTitleLines = 3
        static let bottomMargin: CGFloat = 150
        static let footerTextInset: CGFloat = 40
        /// White keyline drawn around each photo, outside the photo itself.
        static let keylineWidth: CGFloat = 8
        static let photoShadowBlur: CGFloat = 40
        static let photoShadowOffset: CGFloat = 14
        static let photoShadowOpacity: CGFloat = 0.45
        static let eventNameFontSize: CGFloat = 84
        /// Long event names shrink down to this before they are truncated.
        static let eventNameMinFontSize: CGFloat = 44
        static let dateFontSize: CGFloat = 52
        static let footerLineSpacing: CGFloat = 20
        /// Scale of the strips in the guest carousel (half size keeps a large set of backgrounds in memory).
        static let previewScale: CGFloat = 0.5
        /// A framed background keeps at least this share of its height intact at the top and at the bottom.
        static let frameMinimumCapFraction: CGFloat = 0.2
        static let jpegQuality: CGFloat = 0.9
    }

    /// The caption's look: text in white or near-black (whichever contrasts more with the artwork
    /// behind it), with an outline and a soft shadow in the opposite tone.
    enum Caption {
        /// Near-black text colour (white is the other).
        static let inkWhite: CGFloat = 0.11
        /// Relative luminance of the ink, for the contrast comparison.
        static let inkLuminance = 0.012
        /// Outline thickness as a percentage of the font size (half of it lies outside the glyph).
        static let outlinePercent: CGFloat = 11
        static let outlineOpacity: CGFloat = 0.9
        static let shadowOpacity: CGFloat = 0.8
        /// Shadow blur and drop as fractions of the font size.
        static let shadowBlurRatio: CGFloat = 0.22
        static let shadowDropRatio: CGFloat = 0.05
        /// The artwork behind the caption is averaged at this size to pick the text colour.
        static let toneSampleWidth = 32
        static let toneSampleHeight = 12
    }

    enum Backdrops {
        static let manifestName = "backdrops"
        static let manifestExtension = "json"
        /// Id of the built-in gradient used when no bundled art is available.
        static let fallbackID = "builtin-gradient"
        static let fallbackName = "Plain Gradient"
        /// Size of bundled art and of the generated fallback (3:4 portrait).
        static let canvasWidth: CGFloat = 1536
        static let canvasHeight: CGFloat = 2048
        /// Imported photos are downscaled so their long side is at most this.
        static let importMaxPixelSize = 2048
        static let importJPEGQuality: CGFloat = 0.85
        /// Picked photos larger than this are refused before decoding (protects memory).
        static let importMaxDataBytes = 50 * 1024 * 1024
        static let customDirectoryName = "Backdrops"
        static let customIndexFileName = "custom-backdrops.json"
        static let customNamePrefix = "My Backdrop"
    }

    enum Compose {
        static let attachmentFileName = "photobooth-strip.jpg"
        static let attachmentUTI = "public.jpeg"
        static let attachmentMIMEType = "image/jpeg"
    }
}
