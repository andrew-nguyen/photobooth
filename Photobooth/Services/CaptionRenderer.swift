import UIKit

/// Everything the strip caption says and how it is set.
struct StripCaption: Equatable, Sendable {
    /// Title lines as the admin entered them (already trimmed, no blanks).
    let titleLines: [String]
    /// The formatted date line.
    let dateText: String
    let font: CaptionFont

    /// The title fitted to `width`: shared font size, wrapped and limited lines.
    func fittedTitle(width: CGFloat) -> CaptionTitleLayout {
        let font = self.font
        return CaptionTitleFitter.fit(lines: titleLines, maxWidth: width) { text, size in
            (text as NSString).size(withAttributes: [.font: font.titleFont(size: size)]).width
        }
    }
}

/// Draws the caption straight onto the artwork: each line outlined and softly shadowed in the
/// opposite tone so it reads on light, dark and busy backgrounds without a panel behind it.
struct CaptionRenderer {
    let caption: StripCaption
    let title: CaptionTitleLayout
    let tone: CaptionTone

    private struct Line {
        let text: String
        let font: UIFont
        var height: CGFloat { ceil(font.lineHeight) }
    }

    /// Draws the title lines and the date, centred in `rect`.
    func draw(in rect: CGRect, context: CGContext) {
        let titleFont = caption.font.titleFont(size: title.fontSize)
        let dateFont = caption.font.dateFont(size: Constants.Strip.dateFontSize)
        let titleLines = title.lines.map { Line(text: $0, font: titleFont) }
        let dateLine = Line(text: caption.dateText, font: dateFont)
        let gap = titleLines.isEmpty ? 0 : Constants.Strip.footerLineSpacing
        let totalHeight = titleLines.reduce(0) { $0 + $1.height } + gap + dateLine.height
        let textRect = rect.insetBy(dx: Constants.Strip.footerTextInset, dy: 0)
        var top = rect.midY - totalHeight / 2
        for line in titleLines {
            draw(line, top: top, in: textRect, context: context)
            top += line.height
        }
        draw(dateLine, top: top + gap, in: textRect, context: context)
    }

    /// Outline and shadow first, then the fill on top so the outline never thins the letters.
    private func draw(_ line: Line, top: CGFloat, in textRect: CGRect, context: CGContext) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byClipping
        let lineRect = CGRect(x: textRect.minX, y: top, width: textRect.width, height: line.height)
        let size = line.font.pointSize

        context.saveGState()
        context.setLineJoin(.round)
        context.setShadow(
            offset: CGSize(width: 0, height: tone == .lightText ? size * Constants.Caption.shadowDropRatio : 0),
            blur: size * Constants.Caption.shadowBlurRatio,
            color: tone.contrastColor.withAlphaComponent(Constants.Caption.shadowOpacity).cgColor)
        NSAttributedString(string: line.text, attributes: [
            .font: line.font,
            .strokeColor: tone.contrastColor.withAlphaComponent(Constants.Caption.outlineOpacity),
            .strokeWidth: Constants.Caption.outlinePercent,
            .paragraphStyle: paragraph,
        ]).draw(in: lineRect)
        context.restoreGState()

        NSAttributedString(string: line.text, attributes: [
            .font: line.font,
            .foregroundColor: tone.textColor,
            .paragraphStyle: paragraph,
        ]).draw(in: lineRect)
    }
}
