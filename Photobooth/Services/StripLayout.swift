import CoreGraphics

/// Pure geometry of a photo strip: the whole canvas is the background artwork; `frameCount` 3:4
/// portrait photos are stacked down the middle with generous margins so the artwork shows around
/// them, and the caption (title lines and date) sits under the last photo, growing with the title.
///
/// ```
/// topMargin            (artwork, taller: the backdrops' best detail is at the top)
/// [photo 1]            sideMargin | frameWidth | sideMargin
/// spacing
/// [photo N]
/// footerGap
/// [caption]            same width as the photos; taller by `titleLineHeight` per extra title line
/// bottomMargin
/// ```
struct StripLayout: Equatable, Sendable {
    let frameCount: Int
    /// Title lines the caption has room for (at least 1).
    let titleLineCount: Int
    let frameWidth: CGFloat
    let sideMargin: CGFloat
    let topMargin: CGFloat
    let spacing: CGFloat
    let footerGap: CGFloat
    let footerHeight: CGFloat
    let bottomMargin: CGFloat
    let aspectRatio: CGFloat

    init(
        frameCount: Int,
        titleLineCount: Int = 1,
        frameWidth: CGFloat = Constants.Strip.frameWidth,
        sideMargin: CGFloat = Constants.Strip.sideMargin,
        topMargin: CGFloat = Constants.Strip.topMargin,
        spacing: CGFloat = Constants.Strip.frameSpacing,
        footerGap: CGFloat = Constants.Strip.footerGap,
        footerHeight: CGFloat = Constants.Strip.footerHeight,
        bottomMargin: CGFloat = Constants.Strip.bottomMargin,
        aspectRatio: CGFloat = Constants.Compositing.photoAspectRatio
    ) {
        self.frameCount = max(frameCount, 1)
        self.titleLineCount = titleLineCount.clamped(to: 1...Constants.Strip.maxTitleLines)
        self.frameWidth = frameWidth
        self.sideMargin = sideMargin
        self.topMargin = topMargin
        self.spacing = spacing
        self.footerGap = footerGap
        self.footerHeight = footerHeight
        self.bottomMargin = bottomMargin
        self.aspectRatio = aspectRatio
    }

    var frameHeight: CGFloat { (frameWidth / aspectRatio).rounded() }

    /// Height of the caption area: `footerHeight` plus room for each title line after the first.
    var captionHeight: CGFloat {
        footerHeight + CGFloat(titleLineCount - 1) * Constants.Strip.titleLineHeight
    }

    var canvasSize: CGSize {
        let frames = CGFloat(frameCount) * frameHeight + CGFloat(frameCount - 1) * spacing
        return CGSize(width: frameWidth + 2 * sideMargin,
                      height: topMargin + frames + footerGap + captionHeight + bottomMargin)
    }

    var canvasRect: CGRect { CGRect(origin: .zero, size: canvasSize) }

    /// Rect of photo `index` (0-based), top-left origin (UIKit drawing coordinates).
    func frameRect(at index: Int) -> CGRect {
        CGRect(
            x: sideMargin,
            y: topMargin + CGFloat(index) * (frameHeight + spacing),
            width: frameWidth,
            height: frameHeight
        )
    }

    var frameRects: [CGRect] { (0..<frameCount).map(frameRect(at:)) }

    /// The caption area under the last photo, for the title and date.
    var footerRect: CGRect {
        let top = frameRect(at: frameCount - 1).maxY + footerGap
        return CGRect(x: sideMargin, y: top, width: frameWidth, height: captionHeight)
    }
}

/// Aspect-fill `source` into `target`: the rect to draw `source` in so it covers `target`.
func aspectFillRect(for source: CGSize, in target: CGRect) -> CGRect {
    guard source.width > 0, source.height > 0 else { return target }
    let scale = max(target.width / source.width, target.height / source.height)
    let size = CGSize(width: source.width * scale, height: source.height * scale)
    return CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height)
}

/// Aspect-fit `source` into `target`: the largest rect with `source`'s aspect inside `target`.
func aspectFitRect(for source: CGSize, in target: CGRect) -> CGRect {
    guard source.width > 0, source.height > 0 else { return target }
    let scale = min(target.width / source.width, target.height / source.height)
    let size = CGSize(width: source.width * scale, height: source.height * scale)
    return CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height)
}
