import SwiftUI

/// The strip as guests will get it (real layout on the chosen background, placeholder photos),
/// re-rendered off the main thread shortly after the event name, date, photo count, or background change.
struct StripPreviewView: View {
    let input: StripPreviewInput
    let backdropURL: URL?
    let composer: any StripComposing
    var loader: BackdropThumbnailLoader = .stripBackgrounds
    /// Long side of the rendered image, in pixels.
    var maxPixelSize: CGFloat = Constants.Setup.stripPreviewMaxPixelSize

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFit()
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: input) { await rerender() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Strip preview")
        .accessibilityValue("\(input.photoCount) photos, \(input.displayedEventName), \(input.date.formatted(date: .long, time: .omitted))")
    }

    private func rerender() async {
        // The first render is immediate; later ones wait for typing to pause.
        if image != nil {
            do { try await Task.sleep(for: Constants.Setup.stripPreviewDebounce) } catch { return }
        }
        let thumbnail = await loader.thumbnail(id: input.backdropID, url: backdropURL)
        let input = input
        let composer = composer
        let maxPixelSize = maxPixelSize
        let rendered = await Task.detached(priority: .userInitiated) {
            StripPreviewRenderer.render(input, background: thumbnail, composer: composer, maxPixelSize: maxPixelSize)
        }.value
        guard !Task.isCancelled else { return }
        image = rendered
    }
}

#Preview("Strip preview", traits: .portrait) {
    let services = AppServices.fakes()
    let backdrop = services.backdropLibrary.defaultBackdrop.id
    StripPreviewView(
        input: StripPreviewInput(eventName: "Maya’s 30th", date: .now, photoCount: 3, backdropID: backdrop),
        backdropURL: services.backdropLibrary.imageURL(for: backdrop),
        composer: services.stripComposer)
    .frame(height: 400)
}
