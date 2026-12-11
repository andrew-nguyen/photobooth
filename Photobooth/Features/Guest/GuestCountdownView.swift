import SwiftUI

/// Countdown content, drawn over the live preview: "Photo i of N" and, directly beneath it, a
/// large number that drops in on every tick. Both sit in the top band of the screen so the
/// centre and lower two-thirds of the preview (where the guests' faces are) stay unobstructed.
struct GuestCountdownView: View {
    let shot: Int
    let total: Int
    let secondsRemaining: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = GuestStyle.TypeScale.countdownNumber
    @ScaledMetric(relativeTo: .title) private var titleSize = GuestStyle.TypeScale.title

    var body: some View {
        VStack(spacing: GuestStyle.Layout.itemSpacing) {
            Text(GuestCopy.photoProgress(shot: shot, total: total))
                .font(.guest(titleSize, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .padding(.horizontal, GuestStyle.Layout.itemSpacing)
                .guestPanel()
            number
            Spacer(minLength: 0)
        }
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(.horizontal, GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GuestCopy.countdownAccessibility(seconds: secondsRemaining, shot: shot, total: total))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var number: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(Circle().strokeBorder(GuestStyle.Palette.accent, lineWidth: GuestStyle.Size.countdownRing))
                .frame(width: GuestStyle.Size.countdownDisc, height: GuestStyle.Size.countdownDisc)
            Text("\(secondsRemaining)")
                .font(.guest(numberSize, weight: .black))
                .monospacedDigit()
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .guestTextShadow()
                .id(secondsRemaining)
                .transition(numberTransition)
        }
        .frame(width: GuestStyle.Size.countdownDisc, height: GuestStyle.Size.countdownDisc)
        .animation(GuestStyle.Motion.countdownTick, value: secondsRemaining)
    }

    private var numberTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: GuestStyle.Motion.countdownEnterScale).combined(with: .opacity),
            removal: .scale(scale: GuestStyle.Motion.countdownExitScale).combined(with: .opacity))
    }
}

private struct CountdownPreview: View {
    @State private var seconds = Constants.Session.defaultCountdownSeconds

    var body: some View {
        ZStack {
            GuestBackground()
            GuestCountdownView(shot: 1, total: 3, secondsRemaining: seconds)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Constants.Guest.countdownTick)
                seconds = seconds > 1 ? seconds - 1 : Constants.Session.defaultCountdownSeconds
            }
        }
    }
}

#Preview("Countdown", traits: .portrait) {
    CountdownPreview()
}
