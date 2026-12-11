import SwiftUI

/// "Thanks!" The model returns to Attract on its own after `Constants.Guest.doneDisplayDuration`.
struct GuestDoneView: View {
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = GuestStyle.TypeScale.hero
    @ScaledMetric(relativeTo: .body) private var bodySize = GuestStyle.TypeScale.body
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = GuestStyle.Size.doneSymbol
    @State private var celebrate = false

    var body: some View {
        VStack(spacing: GuestStyle.Layout.sectionSpacing) {
            Image(systemName: "heart.circle.fill")
                .font(.system(size: symbolSize))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, GuestStyle.Palette.accent)
                .symbolEffect(.bounce, value: celebrate)
                .accessibilityHidden(true)
            Text(GuestCopy.doneTitle)
                .font(.guest(heroSize, weight: .black))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(GuestCopy.doneSubtitle)
                .font(.guest(bodySize, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(GuestStyle.Palette.secondaryText)
        }
        .padding(GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .onAppear { celebrate = true }
    }
}

#Preview("Done", traits: .portrait) {
    ZStack {
        GuestBackground()
        GuestDoneView()
    }
}
