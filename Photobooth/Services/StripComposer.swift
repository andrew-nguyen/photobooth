import UIKit

/// Builds the strip image. Behind a protocol so the guest flow can use a fast fake in tests.
protocol StripComposing: Sendable {
    /// Draws `artwork` (a backdrop fitted across the whole strip; the built-in gradient when
    /// `nil`), then `photos` stacked down the middle, then the caption straight onto the
    /// artwork: `eventName` (one title line per line of text, bold) and `date` (long format) in
    /// `font`. `scale` below 1 renders a smaller image of the same layout, for previews.
    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, artwork: StripArtwork?, scale: CGFloat) -> UIImage
}

extension StripComposing {
    /// A background that fills the strip.
    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, background: UIImage?, scale: CGFloat) -> UIImage {
        compose(photos: photos, eventName: eventName, date: date, font: font,
                artwork: background.map { StripArtwork(image: $0) }, scale: scale)
    }

    /// Full size, standard font.
    func compose(photos: [UIImage], eventName: String, date: Date, background: UIImage?) -> UIImage {
        compose(photos: photos, eventName: eventName, date: date, font: .system, background: background, scale: 1)
    }
}

/// The real strip renderer. Pure: same input, same output; no side effects.
struct StripComposer: StripComposing {
    let locale: Locale
    let timeZone: TimeZone

    init(locale: Locale = .current, timeZone: TimeZone = .current) {
        self.locale = locale
        self.timeZone = timeZone
    }

    func compose(photos: [UIImage], eventName: String, date: Date, font: CaptionFont, artwork: StripArtwork?, scale: CGFloat) -> UIImage {
        let caption = self.caption(eventName: eventName, date: date, font: font)
        let title = caption.fittedTitle(width: Self.titleWidth)
        let layout = StripLayout(frameCount: photos.count, titleLineCount: title.lines.count)
        let art = artwork.flatMap { $0.image.size.width > 0 && $0.image.size.height > 0 ? $0 : nil }
            ?? StripArtwork(image: GradientBackdrop.uiImage())
        let luminance = BackgroundLuminance.mean(in: layout.footerRect) { art.draw(in: layout.canvasRect) }
        let tone = luminance.map(CaptionTone.init(backgroundLuminance:)) ?? .lightText
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale > 0 ? scale : 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: layout.canvasSize, format: format).image { context in
            UIColor.white.setFill()
            context.fill(layout.canvasRect)
            art.draw(in: layout.canvasRect)
            for (photo, rect) in zip(photos, layout.frameRects) {
                draw(photo, in: rect, context: context.cgContext)
            }
            CaptionRenderer(caption: caption, title: title, tone: tone).draw(in: layout.footerRect, context: context.cgContext)
        }
    }

    /// Width available to a title line.
    static let titleWidth = Constants.Strip.frameWidth - 2 * Constants.Strip.footerTextInset

    /// The caption for an event name (line breaks separate title lines) and date.
    func caption(eventName: String, date: Date, font: CaptionFont) -> StripCaption {
        let lines = eventName.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        return StripCaption(titleLines: lines, dateText: formattedDate(date), font: font)
    }

    /// The strip's pixel size at full scale for this title, e.g. 1180×4400 for 3 photos and one line.
    func canvasSize(photoCount: Int, eventName: String, font: CaptionFont) -> CGSize {
        let title = caption(eventName: eventName, date: Date(), font: font).fittedTitle(width: Self.titleWidth)
        return StripLayout(frameCount: photoCount, titleLineCount: title.lines.count).canvasSize
    }

    /// The footer date text, e.g. "December 10, 2026".
    func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    /// The photo with a soft shadow and a thin white keyline, so it separates from busy artwork.
    private func draw(_ photo: UIImage, in rect: CGRect, context: CGContext) {
        let keyline = rect.insetBy(dx: -Constants.Strip.keylineWidth, dy: -Constants.Strip.keylineWidth)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: Constants.Strip.photoShadowOffset),
            blur: Constants.Strip.photoShadowBlur,
            color: UIColor.black.withAlphaComponent(Constants.Strip.photoShadowOpacity).cgColor)
        UIColor.white.setFill()
        context.fill(keyline)
        context.restoreGState()
        context.saveGState()
        context.clip(to: rect)
        photo.draw(in: aspectFillRect(for: photo.size, in: rect))
        context.restoreGState()
    }
}
