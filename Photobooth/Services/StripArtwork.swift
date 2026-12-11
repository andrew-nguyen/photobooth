import UIKit

/// A strip background image and how it is fitted to the strip.
struct StripArtwork: @unchecked Sendable {
    let image: UIImage
    var fit: BackdropFit = .fill

    /// Draws the artwork across `canvas` in the current UIKit graphics context.
    func draw(in canvas: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)
        guard fit == .frame, let frame = FramedArtworkLayout(artSize: image.size, canvas: canvas) else {
            image.draw(in: aspectFillRect(for: image.size, in: canvas))
            return
        }
        draw(clippedTo: frame.topCap, imageY: canvas.minY, height: frame.scaledHeight, context: context)
        draw(clippedTo: frame.bottomCap, imageY: canvas.maxY - frame.scaledHeight, height: frame.scaledHeight, context: context)
        for (index, tile) in frame.tiles.enumerated() {
            context.saveGState()
            context.clip(to: tile)
            if index.isMultiple(of: 2) == false {
                // Mirror about the tile's middle so each copy continues from the one before it.
                context.translateBy(x: 0, y: 2 * tile.midY)
                context.scaleBy(x: 1, y: -1)
            }
            image.draw(in: CGRect(x: canvas.minX, y: tile.minY - frame.capHeight, width: canvas.width, height: frame.scaledHeight))
            context.restoreGState()
        }
    }

    /// The whole image at `imageY`, `height` tall, showing only the part inside `clip`.
    private func draw(clippedTo clip: CGRect, imageY: CGFloat, height: CGFloat, context: CGContext) {
        context.saveGState()
        context.clip(to: clip)
        image.draw(in: CGRect(x: clip.minX, y: imageY, width: clip.width, height: height))
        context.restoreGState()
    }
}

/// Where the pieces of a `.frame` background go: the art is scaled to the canvas width, its top
/// and bottom caps are kept whole, and the band between them is repeated an odd number of times,
/// every other copy mirrored. An odd count means the last copy ends on the same row the bottom
/// cap starts with, so there is no seam and nothing is stretched. The cap height is chosen to make
/// the copies fit exactly.
struct FramedArtworkLayout: Equatable {
    /// Height of the whole art once scaled to the canvas width.
    let scaledHeight: CGFloat
    /// Height of each cap.
    let capHeight: CGFloat
    let topCap: CGRect
    let bottomCap: CGRect
    /// The repeated middle band, top to bottom. Odd-indexed tiles are drawn mirrored.
    let tiles: [CGRect]

    /// `nil` when the art, scaled to the canvas width, already covers the canvas (plain fill is right).
    init?(artSize: CGSize, canvas: CGRect) {
        guard artSize.width > 0, artSize.height > 0, canvas.width > 0 else { return nil }
        let scaled = artSize.height * canvas.width / artSize.width
        guard canvas.height > scaled + 1 else { return nil }
        // Smallest odd number of copies that leaves each cap at least the minimum share of the art.
        let ratio = canvas.height / scaled
        let minimumCap = Constants.Strip.frameMinimumCapFraction
        var count = Int(((ratio - 2 * minimumCap) / (1 - 2 * minimumCap)).rounded(.up))
        count = max(count, 3)
        if count.isMultiple(of: 2) { count += 1 }
        let cap = (CGFloat(count) * scaled - canvas.height) / (2 * CGFloat(count - 1))
        let band = scaled - 2 * cap
        scaledHeight = scaled
        capHeight = cap
        topCap = CGRect(x: canvas.minX, y: canvas.minY, width: canvas.width, height: cap)
        bottomCap = CGRect(x: canvas.minX, y: canvas.maxY - cap, width: canvas.width, height: cap)
        tiles = (0..<count).map {
            CGRect(x: canvas.minX, y: canvas.minY + cap + CGFloat($0) * band, width: canvas.width, height: band)
        }
    }
}
