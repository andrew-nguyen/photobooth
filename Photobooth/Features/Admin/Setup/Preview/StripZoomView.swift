import SwiftUI

/// The strip preview full screen on a dark backdrop, so the admin can check the layout and read
/// the caption. Tap anywhere, or Done, to close.
struct StripZoomView<Strip: View>: View {
    @ViewBuilder let strip: () -> Strip

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            strip()
                .padding(Constants.Setup.cardPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Closes the full-screen strip")
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(Constants.Setup.cardPadding)
        }
        .environment(\.colorScheme, .dark)
    }
}

#Preview("Strip full screen", traits: .portrait) {
    let services = AppServices.fakes()
    let backdrop = services.backdropLibrary.defaultBackdrop.id
    StripZoomView {
        StripPreviewView(
            input: StripPreviewInput(eventName: "Maya’s 30th\nBirthday Bash", date: .now, photoCount: 3, backdropID: backdrop),
            backdropURL: services.backdropLibrary.imageURL(for: backdrop),
            composer: services.stripComposer,
            maxPixelSize: Constants.Setup.stripZoomMaxPixelSize)
    }
}
