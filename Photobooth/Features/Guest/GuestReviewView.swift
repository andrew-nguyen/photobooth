import SwiftUI

/// The finished strip beside big Send and Retake buttons. The strip is fitted to the full
/// screen height, so even a 6-photo strip is visible whole on a portrait iPad.
struct GuestReviewView: View {
    let strip: UIImage
    /// Retake is shown only while this is true (once per turn).
    let canRetake: Bool
    let onSend: () -> Void
    let onRetake: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = GuestStyle.TypeScale.title
    @ScaledMetric(relativeTo: .title) private var buttonSize = GuestStyle.TypeScale.button

    var body: some View {
        HStack(alignment: .center, spacing: GuestStyle.Layout.sectionSpacing) {
            GuestStripImage(strip: strip)
            actions
                .frame(width: GuestStyle.Layout.reviewActionsWidth)
        }
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(GuestStyle.Motion.screenChange, value: canRetake)
    }

    private var actions: some View {
        VStack(spacing: GuestStyle.Layout.sectionSpacing) {
            Text(GuestCopy.reviewTitle)
                .font(.guest(titleSize, weight: .black))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Button(action: onSend) {
                Label(GuestCopy.sendButton, systemImage: "paperplane.fill")
                    .font(.guest(buttonSize, weight: .heavy))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GuestPrimaryButtonStyle())
            .accessibilityHint(GuestCopy.sendHint)
            if canRetake {
                Button(action: onRetake) {
                    Label(GuestCopy.retakeButton, systemImage: "arrow.counterclockwise")
                        .font(.guest(buttonSize, weight: .bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GuestSecondaryButtonStyle())
                .accessibilityHint(GuestCopy.retakeHint)
                .transition(.opacity.combined(with: .scale))
            }
        }
    }
}

#Preview("Review, 3 photos", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestReviewView(strip: GuestStripImage.previewStrip(), canRetake: true, onSend: {}, onRetake: {})
    }
}

#Preview("Review, 6 photos, retake used", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestReviewView(strip: GuestStripImage.previewStrip(photoCount: 6), canRetake: false, onSend: {}, onRetake: {})
    }
}
