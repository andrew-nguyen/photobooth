import SwiftUI

/// Shown while the strip is being built (usually under a second).
struct GuestComposingView: View {
    @ScaledMetric(relativeTo: .title) private var titleSize = GuestStyle.TypeScale.title

    var body: some View {
        VStack(spacing: GuestStyle.Layout.sectionSpacing) {
            ProgressView()
                .controlSize(.extraLarge)
                .tint(.white)
            Text(GuestCopy.composing)
                .font(.guest(titleSize, weight: .heavy))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
        .guestPanel()
        .padding(GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Composing", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestComposingView()
    }
}
