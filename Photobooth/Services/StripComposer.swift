import UIKit

/// Builds the strip image. Behind a protocol so the guest flow can use a fast fake in tests.
protocol StripComposing: Sendable {
    /// Draws `background` (the session's backdrop, aspect-filled across the whole strip; the
    /// built-in gradient when `nil`), then `photos` stacked down the middle, then `eventName`
    /// (bold) and `date` (long format) on a white footer plate.
    func compose(photos: [UIImage], eventName: String, date: Date, background: UIImage?) -> UIImage
}

/// The real strip renderer. Pure: same input, same output; no side effects.
struct StripComposer: StripComposing {
    let locale: Locale
    let timeZone: TimeZone

    init(locale: Locale = .current, timeZone: TimeZone = .current) {
        self.locale = locale
        self.timeZone = timeZone
    }

    func compose(photos: [UIImage], eventName: String, date: Date, background: UIImage?) -> UIImage {
        let layout = StripLayout(frameCount: photos.count)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: layout.canvasSize, format: format).image { context in
            drawBackground(background, in: layout.canvasRect, context: context.cgContext)
            for (photo, rect) in zip(photos, layout.frameRects) {
                draw(photo, in: rect, context: context.cgContext)
            }
            drawFooter(eventName: eventName, date: date, in: layout.footerRect, context: context.cgContext)
        }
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

    /// The artwork across the whole canvas. A missing or empty image falls back to the built-in
    /// gradient, so a strip is never blank.
    private func drawBackground(_ background: UIImage?, in canvas: CGRect, context: CGContext) {
        UIColor.white.setFill()
        context.fill(canvas)
        let art = background.flatMap { $0.size.width > 0 && $0.size.height > 0 ? $0 : nil } ?? GradientBackdrop.uiImage()
        context.saveGState()
        context.clip(to: canvas)
        art.draw(in: aspectFillRect(for: art.size, in: canvas))
        context.restoreGState()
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

    /// Event name and date on a white rounded plate, legible over any backdrop.
    private func drawFooter(eventName: String, date: Date, in rect: CGRect, context: CGContext) {
        let plate = UIBezierPath(roundedRect: rect, cornerRadius: Constants.Strip.footerCornerRadius)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: Constants.Strip.photoShadowOffset),
            blur: Constants.Strip.photoShadowBlur,
            color: UIColor.black.withAlphaComponent(Constants.Strip.photoShadowOpacity).cgColor)
        UIColor.white.setFill()
        plate.fill()
        context.restoreGState()

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let textRect = rect.insetBy(dx: Constants.Strip.footerTextInset, dy: 0)
        let name = NSAttributedString(string: eventName, attributes: [
            .font: Self.nameFont(for: eventName, fitting: textRect.width),
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph,
        ])
        let dateText = NSAttributedString(string: formattedDate(date), attributes: [
            .font: UIFont.systemFont(ofSize: Constants.Strip.dateFontSize, weight: .regular),
            .foregroundColor: UIColor.darkGray,
            .paragraphStyle: paragraph,
        ])
        let nameHeight = ceil(name.size().height)
        let dateHeight = ceil(dateText.size().height)
        let top = rect.midY - (nameHeight + Constants.Strip.footerLineSpacing + dateHeight) / 2
        name.draw(in: CGRect(x: textRect.minX, y: top, width: textRect.width, height: nameHeight))
        let dateTop = top + nameHeight + Constants.Strip.footerLineSpacing
        dateText.draw(in: CGRect(x: textRect.minX, y: dateTop, width: textRect.width, height: dateHeight))
    }

    /// The bold name font, shrunk (down to `eventNameMinFontSize`) so the name fits on one line.
    static func nameFont(for name: String, fitting width: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: Constants.Strip.eventNameFontSize, weight: .bold)
        let natural = (name as NSString).size(withAttributes: [.font: base]).width
        guard natural > width, natural > 0 else { return base }
        let size = max(Constants.Strip.eventNameMinFontSize, (Constants.Strip.eventNameFontSize * width / natural).rounded(.down))
        return UIFont.systemFont(ofSize: size, weight: .bold)
    }
}
