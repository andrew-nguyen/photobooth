import SwiftUI

/// Visual tokens for the admin screens (PIN pad, Setup), so views carry no loose numbers.
/// Feature-level sizes (touch targets, card padding, PIN key size) live in `Constants.Setup` / `Constants.Admin`.
enum AdminStyle {
    enum Spacing {
        static let hairline: CGFloat = 2
        static let tight: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let regular: CGFloat = 16
        static let chipHorizontal: CGFloat = 18
        /// Extra breathing room around one-message sheets (e.g. the Guided Access reminder).
        static let sheetPaddingScale: CGFloat = 1.5
    }

    enum Opacity {
        static let disabled: Double = 0.35
        static let hairline: Double = 0.1
        static let fieldBorder: Double = 0.12
        static let tileBorder: Double = 0.08
        static let noticeFill: Double = 0.12
    }

    enum Size {
        static let welcomeIcon: CGFloat = 56
        static let reminderIcon: CGFloat = 64
        static let importIcon: CGFloat = 34
        /// Minimum hit area for small secondary buttons (Apple's 44 pt guideline).
        static let minimumHitArea: CGFloat = 44
        static let stepperValueMinWidth: CGFloat = 110
        static let statusLineMinHeight: CGFloat = 28
        static let borderWidth: CGFloat = 1
        /// Diameter of the numbered badge on a chosen strip background.
        static let selectionBadge: CGFloat = 30
        /// Point size of the font names in the caption font picker.
        static let fontChipText: CGFloat = 20
        static let emphasisBorderWidth: CGFloat = 2
        static let importTileDash: [CGFloat] = [8, 6]
        /// Width caps for the full-screen admin notices (storage unavailable, unreadable PIN).
        static let noticeMaxWidth: CGFloat = 620
        static let confirmationFieldWidth: CGFloat = 320
    }

    enum Text {
        static let minimumScaleFactor: CGFloat = 0.75
        static let summaryLineLimit = 3
        static let tileNameLineLimit = 2
    }

    enum Motion {
        static let thumbnailFade: Animation = .easeOut(duration: 0.15)
        static let gate: Animation = .easeInOut(duration: 0.2)
    }
}
