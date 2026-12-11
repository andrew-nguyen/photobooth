import SwiftUI

/// The strip the guest tapped in the carousel, shown large beside "Use this strip" and "Back".
struct GuestStripConfirmView: View {
    let strip: UIImage
    let onConfirm: () -> Void
    let onBack: () -> Void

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
    }

    private var actions: some View {
        VStack(spacing: GuestStyle.Layout.sectionSpacing) {
            Text(GuestCopy.confirmStripTitle)
                .font(.guest(titleSize, weight: .black))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Button(action: onConfirm) {
                Label(GuestCopy.confirmStripButton, systemImage: "checkmark")
                    .font(.guest(buttonSize, weight: .heavy))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GuestPrimaryButtonStyle())
            .accessibilityHint(GuestCopy.confirmStripHint)
            Button(action: onBack) {
                Label(GuestCopy.backToStripsButton, systemImage: "chevron.left")
                    .font(.guest(buttonSize, weight: .bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GuestSecondaryButtonStyle())
            .accessibilityHint(GuestCopy.backToStripsHint)
        }
    }
}

#Preview("Confirm strip", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestStripConfirmView(strip: GuestStripImage.previewStrip(), onConfirm: {}, onBack: {})
    }
}
