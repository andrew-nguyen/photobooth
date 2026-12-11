import SwiftUI

/// Non-blocking warning that the latest photos could not be saved to the album.
/// The guest flow carries on underneath; the banner stays until dismissed or the next save.
struct GuestSaveBanner: View {
    let message: String
    let onDismiss: () -> Void

    @ScaledMetric(relativeTo: .headline) private var titleSize = GuestStyle.TypeScale.body
    @ScaledMetric(relativeTo: .body) private var messageSize = GuestStyle.TypeScale.bannerMessage

    var body: some View {
        HStack(alignment: .center, spacing: GuestStyle.Layout.itemSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.guest(titleSize))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: GuestStyle.Layout.textSpacing) {
                Text(GuestCopy.saveFailedTitle)
                    .font(.guest(titleSize, weight: .heavy))
                Text(message)
                    .font(.guest(messageSize, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.guest(titleSize, weight: .heavy))
                    .frame(width: GuestStyle.Size.dismissButton, height: GuestStyle.Size.dismissButton)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(GuestCopy.dismissBanner)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, GuestStyle.Layout.panelPadding)
        .padding(.vertical, GuestStyle.Layout.itemSpacing)
        .background(GuestStyle.Palette.warning, in: RoundedRectangle(cornerRadius: GuestStyle.Layout.panelCornerRadius))
        .shadow(color: GuestStyle.Palette.shadow, radius: GuestStyle.Effects.buttonShadowRadius)
        .frame(maxWidth: GuestStyle.Layout.contentMaxWidth)
    }
}

#Preview("Save banner", traits: .portrait) {
    ZStack(alignment: .top) {
        GuestBackground()
        GuestSaveBanner(message: "Photos access is turned off. Ask the host to allow it in Settings.", onDismiss: {})
            .padding(.top, GuestStyle.Layout.reservedCorner)
    }
}
