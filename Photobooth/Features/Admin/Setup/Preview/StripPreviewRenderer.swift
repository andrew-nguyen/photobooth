import UIKit

/// What the strip preview depends on. A change re-renders it (after a debounce).
struct StripPreviewInput: Equatable, Sendable {
    let eventName: String
    let date: Date
    let photoCount: Int
    let backdropID: String
    var font: CaptionFont = .system
    var fit: BackdropFit = .fill

    /// The title drawn under the photos (line breaks kept): the typed name, or a placeholder so the layout is visible.
    var displayedEventName: String {
        eventName.trimmed.isEmpty ? Constants.Setup.placeholderEventName : eventName.trimmed
    }
}

/// Renders the strip preview with the real `StripComposer` layout on the chosen background, using
/// placeholder photos (a guest silhouette). Pure and thread-safe; call off the main thread.
enum StripPreviewRenderer {
    static func render(
        _ input: StripPreviewInput,
        background: UIImage?,
        composer: any StripComposing,
        maxPixelSize: CGFloat = Constants.Setup.stripPreviewMaxPixelSize
    ) -> UIImage? {
        let frame = placeholderFrame()
        let frames = Array(repeating: frame, count: max(input.photoCount, 1))
        // Rendered straight at preview size: a full-size strip would be thrown away after shrinking.
        let fullHeight = StripLayout(frameCount: frames.count, titleLineCount: Constants.Strip.maxTitleLines).canvasSize.height
        return composer.compose(photos: frames, eventName: input.displayedEventName, date: input.date,
                                font: input.font,
                                artwork: background.map { StripArtwork(image: $0, fit: input.fit) }, scale: min(1, maxPixelSize / fullHeight))
    }

    /// A small 3:4 stand-in photo: a neutral fill with a translucent person silhouette.
    static func placeholderFrame() -> UIImage {
        let width = CGFloat(Constants.Setup.thumbnailMaxPixelSize) * Constants.Compositing.photoAspectRatio
        let size = CGSize(width: width.rounded(), height: CGFloat(Constants.Setup.thumbnailMaxPixelSize))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let bounds = CGRect(origin: .zero, size: size)
            UIColor.systemGray3.setFill()
            context.fill(bounds)
            drawSilhouette(in: bounds)
        }
    }

    private static func drawSilhouette(in bounds: CGRect) {
        let configuration = UIImage.SymbolConfiguration(pointSize: bounds.width * 0.7, weight: .regular)
        guard let symbol = UIImage(systemName: "person.fill", withConfiguration: configuration)?
            .withTintColor(UIColor.white.withAlphaComponent(0.75), renderingMode: .alwaysOriginal) else { return }
        let symbolSize = symbol.size
        let origin = CGPoint(x: bounds.midX - symbolSize.width / 2, y: bounds.maxY - symbolSize.height)
        symbol.draw(in: CGRect(origin: origin, size: symbolSize))
    }
}
