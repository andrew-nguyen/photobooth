import SwiftUI

/// Attract screen content, drawn over the live preview: event name up top (in the session's
/// caption font, so it matches the strips), one huge Start button.
struct GuestAttractView: View {
    let eventName: String
    /// The session's caption font; the event name is lettered in its title face.
    var font: CaptionFont = .system
    let photoCount: Int
    /// Plain-language camera problem, shown above the button when the preview can't start.
    let cameraProblem: String?
    /// False while the camera can't take photos: Start is dimmed and does nothing.
    var isStartEnabled = true
    let onStart: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var eventNameSize = GuestStyle.TypeScale.eventName
    @ScaledMetric(relativeTo: .title) private var startSize = GuestStyle.TypeScale.startButton
    @ScaledMetric(relativeTo: .body) private var bodySize = GuestStyle.TypeScale.body
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: GuestStyle.Layout.sectionSpacing) {
            Text(eventName)
                .font(Font(font.titleFont(size: eventNameSize)))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .guestPanel()
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let cameraProblem {
                Label(cameraProblem, systemImage: "video.slash.fill")
                    .font(.guest(bodySize, weight: .semibold))
                    .foregroundStyle(.white)
                    .guestPanel()
            }
            Text(GuestCopy.attractPrompt(photoCount: photoCount))
                .font(.guest(bodySize, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .guestPanel()
            startButton
        }
        .frame(maxWidth: GuestStyle.Layout.contentMaxWidth)
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { isPulsing = !reduceMotion }
    }

    private var startButton: some View {
        Button(action: onStart) {
            Label(GuestCopy.startButton, systemImage: "camera.fill")
                .font(.guest(startSize, weight: .heavy))
        }
        .buttonStyle(GuestPrimaryButtonStyle(
            height: GuestStyle.Size.startButtonHeight, minWidth: GuestStyle.Size.startButtonWidth))
        .disabled(!isStartEnabled)
        .scaleEffect(isPulsing && isStartEnabled ? GuestStyle.Motion.attractPulseScale : 1)
        .animation(isPulsing && isStartEnabled ? GuestStyle.Motion.attractPulse : .default, value: isPulsing)
        .accessibilityLabel(GuestCopy.startButton)
        .accessibilityHint(isStartEnabled ? GuestCopy.startHint : GuestCopy.startUnavailableHint)
    }
}

#Preview("Attract", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestAttractView(eventName: "Maya's 30th Birthday", font: .snellRoundhand, photoCount: 3, cameraProblem: nil, onStart: {})
    }
}
