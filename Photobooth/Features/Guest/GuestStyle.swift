import AudioToolbox
import SwiftUI

/// Visual tunables for the guest screens: one place for sizes, colours, type and motion.
/// App-wide behaviour tunables (timings, touch-target minimum) stay in `Constants.Guest`.
enum GuestStyle {
    enum Layout {
        /// Kept free of guest controls: the admin hot zone sits in the top-left corner.
        static let reservedCorner: CGFloat = Constants.Admin.hotZoneSize
        static let screenPadding: CGFloat = 48
        static let sectionSpacing: CGFloat = 32
        static let itemSpacing: CGFloat = 16
        static let textSpacing: CGFloat = 4
        /// Width cap for text and form columns so lines stay readable on a portrait iPad.
        static let contentMaxWidth: CGFloat = 640
        static let panelCornerRadius: CGFloat = 32
        static let panelPadding: CGFloat = 28
        /// Width of the button column beside the strip on Review.
        static let reviewActionsWidth: CGFloat = 340
        static let stripCornerRadius: CGFloat = 12
        static let stripShadowRadius: CGFloat = 24
        /// Gap between strips in the carousel.
        static let carouselSpacing: CGFloat = 28
        /// Shadow radius of a carousel strip, also kept clear above and below so it isn't clipped.
        static let carouselShadowRoom: CGFloat = 14
        /// Vertical rhythm on the Send screen (tighter than `sectionSpacing` so the number pad fits).
        static let sendSpacing: CGFloat = 24
        static let numberPadSpacing: CGFloat = 12
    }

    enum Size {
        /// Height of every primary and secondary action (never below the spec minimum).
        static let actionHeight: CGFloat = max(Constants.Guest.minPrimaryTouchTarget, 96)
        /// The one very large Start button on Attract.
        static let startButtonHeight: CGFloat = 136
        static let startButtonWidth: CGFloat = 480
        static let actionMinWidth: CGFloat = 280
        /// Diameter of the disc behind the countdown number. Kept small enough that the pill plus the
        /// disc stay in the top third of a portrait iPad, clear of the guests' faces.
        static let countdownDisc: CGFloat = 168
        static let countdownRing: CGFloat = 8
        /// Height of one number-pad key (never below the touch-target minimum).
        static let numberKeyHeight: CGFloat = max(Constants.Guest.minPrimaryTouchTarget, 88)
        /// Gap between the Text / Email picker's outline and its selected highlight.
        static let segmentInset: CGFloat = 6
        static let dismissButton: CGFloat = 44
        static let textFieldHeight: CGFloat = Constants.Guest.minPrimaryTouchTarget
        static let doneSymbol: CGFloat = 140
    }

    /// Base point sizes; views wrap them in `@ScaledMetric` so they follow Dynamic Type.
    enum TypeScale {
        static let countdownNumber: CGFloat = 112
        static let numberKey: CGFloat = 40
        static let hero: CGFloat = 88
        static let eventName: CGFloat = 60
        static let title: CGFloat = 48
        static let button: CGFloat = 34
        static let startButton: CGFloat = 48
        static let body: CGFloat = 26
        static let bannerMessage: CGFloat = 20
        static let field: CGFloat = 34
        /// Smallest shrink allowed for single-line hero text before it wraps.
        static let minimumScaleFactor: CGFloat = 0.5
        /// Upper bound for Dynamic Type so kiosk layouts never overflow the screen.
        static let maxDynamicType: DynamicTypeSize = .accessibility2
    }

    enum Palette {
        /// Deep magenta: white bold text on it passes WCAG AA.
        static let accent = Color(red: 0.84, green: 0.07, blue: 0.40)
        static let accentPressed = Color(red: 0.66, green: 0.04, blue: 0.31)
        static let onAccent = Color.white
        static let secondaryText = Color.white.opacity(0.85)
        static let outline = Color.white.opacity(0.6)
        static let outlinePressed = Color.white.opacity(0.9)
        static let buttonHighlight = Color.white.opacity(0.35)
        static let valid = Color.green
        static let backgroundTop = Color(red: 0.16, green: 0.05, blue: 0.30)
        static let backgroundBottom = Color(red: 0.02, green: 0.02, blue: 0.08)
        static let glow = Color(red: 0.98, green: 0.36, blue: 0.62)
        static let warning = Color(red: 0.75, green: 0.12, blue: 0.12)
        /// Darkening applied over the live preview so text stays legible on any backdrop.
        static let previewScrim = Color.black.opacity(0.35)
        static let shadow = Color.black.opacity(0.45)
        static let flash = Color.white
    }

    enum Motion {
        static let screenChange = Animation.spring(response: 0.5, dampingFraction: 0.86)
        static let countdownTick = Animation.spring(response: 0.38, dampingFraction: 0.62)
        /// Insertion scale for a new countdown number (it "drops in").
        static let countdownEnterScale: CGFloat = 1.6
        static let countdownExitScale: CGFloat = 0.6
        static let flashFade = Animation.easeOut(duration: 0.45)
        /// Flash strength when Reduce Motion is on (softer, still signals the shot).
        static let reducedFlashOpacity: Double = 0.5
        static let freezeSettle = Animation.easeOut(duration: 0.3)
        static let freezeStartScale: CGFloat = 1.04
        static let pressedScale: CGFloat = 0.96
        static let pressAnimation = Animation.easeOut(duration: 0.12)
        static let attractPulse = Animation.easeInOut(duration: 1.4).repeatForever(autoreverses: true)
        static let attractPulseScale: CGFloat = 1.05
        static let bannerChange = Animation.spring(response: 0.4, dampingFraction: 0.85)
    }

    enum Effects {
        static let textShadowRadius: CGFloat = 8
        static let textShadowOffset: CGFloat = 2
        static let buttonShadowRadius: CGFloat = 16
        static let buttonShadowOffset: CGFloat = 6
        static let buttonBorderWidth: CGFloat = 2
        static let secondaryBorderWidth: CGFloat = 3
        static let disabledOpacity: Double = 0.4
        static let glowOpacity: Double = 0.35
        static let glowRadius: CGFloat = 700
        /// Fraction of the screen height darkened at the top and bottom of the live preview.
        static let vignetteEdge: CGFloat = 0.22
    }

    enum Sound {
        /// iOS system "photo shutter" sound.
        static let shutter: SystemSoundID = 1108
    }
}

// MARK: - Backgrounds and scrims

/// Festive dark gradient used behind screens that don't show the live camera.
struct GuestBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [GuestStyle.Palette.backgroundTop, GuestStyle.Palette.backgroundBottom],
                startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [GuestStyle.Palette.glow.opacity(GuestStyle.Effects.glowOpacity), .clear],
                center: .topTrailing, startRadius: 0, endRadius: GuestStyle.Effects.glowRadius)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Puts content on a dark material panel so it reads over any backdrop or photo.
    func guestPanel(cornerRadius: CGFloat = GuestStyle.Layout.panelCornerRadius) -> some View {
        padding(GuestStyle.Layout.panelPadding)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .environment(\.colorScheme, .dark)
    }

    /// Soft drop shadow for text placed directly on imagery.
    func guestTextShadow() -> some View {
        shadow(
            color: GuestStyle.Palette.shadow, radius: GuestStyle.Effects.textShadowRadius,
            x: 0, y: GuestStyle.Effects.textShadowOffset)
    }
}

// MARK: - Buttons

/// Filled, high-contrast capsule for the main action on a screen.
struct GuestPrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = GuestStyle.Size.actionHeight
    var minWidth: CGFloat = GuestStyle.Size.actionMinWidth
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(GuestStyle.Palette.onAccent)
            .lineLimit(1)
            .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
            .padding(.horizontal, GuestStyle.Layout.sectionSpacing)
            .frame(minWidth: minWidth, minHeight: height)
            .background(
                Capsule().fill(configuration.isPressed ? GuestStyle.Palette.accentPressed : GuestStyle.Palette.accent))
            .overlay(Capsule().strokeBorder(GuestStyle.Palette.buttonHighlight, lineWidth: GuestStyle.Effects.buttonBorderWidth))
            .shadow(
                color: GuestStyle.Palette.shadow, radius: GuestStyle.Effects.buttonShadowRadius,
                y: GuestStyle.Effects.buttonShadowOffset)
            .opacity(isEnabled ? 1 : GuestStyle.Effects.disabledOpacity)
            .scaleEffect(configuration.isPressed ? GuestStyle.Motion.pressedScale : 1)
            .animation(GuestStyle.Motion.pressAnimation, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Outlined capsule on dark material for secondary actions (Retake, Skip).
struct GuestSecondaryButtonStyle: ButtonStyle {
    var height: CGFloat = GuestStyle.Size.actionHeight
    var minWidth: CGFloat = GuestStyle.Size.actionMinWidth
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
            .padding(.horizontal, GuestStyle.Layout.sectionSpacing)
            .frame(minWidth: minWidth, minHeight: height)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(configuration.isPressed ? GuestStyle.Palette.outlinePressed : GuestStyle.Palette.outline, lineWidth: GuestStyle.Effects.secondaryBorderWidth))
            .environment(\.colorScheme, .dark)
            .opacity(isEnabled ? 1 : GuestStyle.Effects.disabledOpacity)
            .scaleEffect(configuration.isPressed ? GuestStyle.Motion.pressedScale : 1)
            .animation(GuestStyle.Motion.pressAnimation, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Rounded, bold type used across the guest screens, scaled with Dynamic Type by the caller.
extension Font {
    static func guest(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}
