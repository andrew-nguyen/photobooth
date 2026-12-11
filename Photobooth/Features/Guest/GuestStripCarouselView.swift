import SwiftUI

/// The guest's strip on every session background, side by side and scrolling left and right
/// (several are visible at once). Tapping a strip picks it and goes straight to Send. Retake sits
/// underneath while it is still available.
struct GuestStripCarouselView: View {
    let options: [StripOption]
    /// Retake is shown only while this is true (once per turn).
    let canRetake: Bool
    let onPick: (StripOption) -> Void
    let onRetake: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = GuestStyle.TypeScale.title
    @ScaledMetric(relativeTo: .title) private var buttonSize = GuestStyle.TypeScale.button

    var body: some View {
        VStack(spacing: GuestStyle.Layout.sendSpacing) {
            Text(GuestCopy.carouselTitle)
                .font(.guest(titleSize, weight: .black))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(GuestStyle.TypeScale.minimumScaleFactor)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, GuestStyle.Layout.screenPadding)
            strips
            if canRetake {
                Button(action: onRetake) {
                    Label(GuestCopy.retakeButton, systemImage: "arrow.counterclockwise")
                        .font(.guest(buttonSize, weight: .bold))
                }
                .buttonStyle(GuestSecondaryButtonStyle())
                .accessibilityHint(GuestCopy.retakeHint)
                .transition(.opacity.combined(with: .scale))
            }
        }
        .padding(.top, GuestStyle.Layout.reservedCorner)
        .padding(.bottom, GuestStyle.Layout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(GuestStyle.Motion.screenChange, value: canRetake)
    }

    /// Each strip is as tall as the space allows, so its width follows from the strip's shape and
    /// a portrait iPad shows about three. A short row is centred instead of hugging the left edge.
    private var strips: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: GuestStyle.Layout.carouselSpacing) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                        Button { onPick(option) } label: {
                            Image(uiImage: option.preview)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: GuestStyle.Layout.stripCornerRadius, style: .continuous))
                        }
                        .buttonStyle(GuestStripButtonStyle())
                        .accessibilityLabel(GuestCopy.stripOption(index: index + 1, total: options.count))
                        .accessibilityHint(GuestCopy.stripOptionHint)
                    }
                }
                .padding(.horizontal, GuestStyle.Layout.screenPadding)
                .padding(.vertical, GuestStyle.Layout.carouselShadowRoom)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
        }
    }
}

/// A strip that dips slightly while pressed, so the tap is felt before the screen changes.
private struct GuestStripButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .shadow(color: GuestStyle.Palette.shadow, radius: GuestStyle.Layout.carouselShadowRoom)
            .scaleEffect(configuration.isPressed ? GuestStyle.Motion.pressedScale : 1)
            .animation(GuestStyle.Motion.pressAnimation, value: configuration.isPressed)
    }
}

#Preview("Strip carousel", traits: .portrait) {
    let colors: [UIColor] = [.systemIndigo, .systemPink, .systemGreen, .systemOrange, .systemTeal]
    let options = colors.enumerated().map { index, color in
        StripOption(
            backdropID: "preview-\(index)",
            preview: StripComposer().compose(
                photos: GuestStripImage.previewPhotos(), eventName: "Maya's 30th\nBirthday", date: Date(), font: .rounded,
                background: FakePhotoCapturer.solidImage(size: CGSize(width: 30, height: 40), color: color),
                scale: Constants.Strip.previewScale))
    }
    return ZStack {
        GuestBackground()
        GuestStripCarouselView(options: options, canRetake: true, onPick: { _ in }, onRetake: {})
    }
}
