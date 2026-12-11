import Foundation
import Testing
import UIKit
@testable import Photobooth

/// Border artwork (`fit: frame`) keeps both sides on the strip: it is scaled to the strip's width
/// and its middle band repeats, instead of being enlarged until the sides are cropped off.
struct StripArtworkTests {
    /// The rustic art's shape.
    let artSize = CGSize(width: 941, height: 1672)

    @Test(arguments: 1...6, 1...3)
    func framedLayoutCoversTheStripExactly(photoCount: Int, titleLines: Int) throws {
        let canvas = StripLayout(frameCount: photoCount, titleLineCount: titleLines).canvasRect
        guard let frame = FramedArtworkLayout(artSize: artSize, canvas: canvas) else {
            #expect(artSize.height * canvas.width / artSize.width + 1 >= canvas.height, "only skipped when the art already covers the strip")
            return
        }
        #expect(frame.tiles.count >= 3)
        #expect(!frame.tiles.count.isMultiple(of: 2), "an odd count ends on the row the bottom cap starts with")
        #expect(frame.capHeight >= frame.scaledHeight * Constants.Strip.frameMinimumCapFraction - 0.5)
        #expect(frame.capHeight < frame.scaledHeight / 2)
        #expect(frame.topCap.minY == canvas.minY)
        #expect(abs(frame.bottomCap.maxY - canvas.maxY) < 0.01)
        var y = frame.topCap.maxY
        for tile in frame.tiles {
            #expect(abs(tile.minY - y) < 0.01)
            #expect(tile.width == canvas.width)
            #expect(abs(tile.height - (frame.scaledHeight - 2 * frame.capHeight)) < 0.01, "the band is never stretched")
            y = tile.maxY
        }
        #expect(abs(y - frame.bottomCap.minY) < 0.01)
    }

    @Test func artThatAlreadyCoversTheStripIsNotFramed() {
        #expect(FramedArtworkLayout(artSize: CGSize(width: 100, height: 400), canvas: CGRect(x: 0, y: 0, width: 100, height: 300)) == nil)
        #expect(FramedArtworkLayout(artSize: .zero, canvas: CGRect(x: 0, y: 0, width: 100, height: 300)) == nil)
    }

    // MARK: Drawing

    /// 100×200 art: a red left border, a blue right border, and a green centre whose brightness
    /// rises smoothly from top to bottom (so any seam shows as a jump between rows).
    private func borderArt() -> UIImage {
        let size = CGSize(width: 100, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            for row in 0..<200 {
                UIColor(red: 0, green: 0.2 + 0.6 * CGFloat(row) / 199, blue: 0, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: row, width: 100, height: 1))
            }
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 15, height: 200))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 85, y: 0, width: 15, height: 200))
        }
    }

    private func render(_ artwork: StripArtwork, canvas: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            artwork.draw(in: CGRect(origin: .zero, size: canvas))
        }
    }

    private func pixel(_ image: UIImage, _ x: Int, _ y: Int) throws -> [UInt8] {
        let cgImage = try #require(image.cgImage)
        return ImageTestSupport.pixel(of: CIImage(cgImage: cgImage), at: CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(cgImage.height - 1 - y) + 0.5))
    }

    @Test func framedArtKeepsBothSideBordersDownTheWholeStrip() throws {
        let image = render(StripArtwork(image: borderArt(), fit: .frame), canvas: CGSize(width: 100, height: 520))
        for y in [5, 130, 260, 390, 515] {
            #expect(ImageTestSupport.isRed(try pixel(image, 5, y)), "left border at row \(y)")
            #expect(ImageTestSupport.isBlue(try pixel(image, 94, y)), "right border at row \(y)")
        }
    }

    @Test func filledArtLosesItsSideBorders() throws {
        let image = render(StripArtwork(image: borderArt()), canvas: CGSize(width: 100, height: 520))
        #expect(!ImageTestSupport.isRed(try pixel(image, 5, 260)))
        #expect(!ImageTestSupport.isBlue(try pixel(image, 94, 260)))
    }

    @Test func framedArtKeepsItsEndsAndHasNoSeams() throws {
        let image = render(StripArtwork(image: borderArt(), fit: .frame), canvas: CGSize(width: 100, height: 520))
        let greens = try (0..<520).map { Int(try pixel(image, 50, $0)[1]) }
        #expect(abs(greens[0] - Int(0.2 * 255)) <= 3, "starts with the art's top row")
        #expect(abs(greens[519] - Int(0.8 * 255)) <= 3, "ends with the art's bottom row")
        let biggestJump = zip(greens, greens.dropFirst()).map { abs($0 - $1) }.max() ?? 0
        #expect(biggestJump <= 3, "rows change smoothly everywhere, so no join is visible")
    }

    // MARK: Where the setting comes from

    @Test func manifestMarksFramedBackdrops() throws {
        let json = """
        [{ "id": "a", "name": "A", "category": "holidays", "file": "a.jpg", "fit": "frame" },
         { "id": "b", "name": "B", "category": "holidays", "file": "b.jpg" },
         { "id": "c", "name": "C", "category": "holidays", "file": "c.jpg", "fit": "sideways" }]
        """
        #expect(try BackdropManifest.parse(Data(json.utf8)).map(\.fit) == [.frame, .fill, .fill])
    }

    @Test func backdropsSavedBeforeFitExistedLoadAsFill() throws {
        let saved = try JSONEncoder().encode(Backdrop(id: "x", name: "X", category: .custom, source: .imported(fileName: "x.jpg")))
        var object = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        object["fit"] = nil
        let decoded = try JSONDecoder().decode(Backdrop.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.fit == .fill)
        let framed = Backdrop(id: "y", name: "Y", category: .holidays, source: .bundled(fileName: "y.jpg"), fit: .frame)
        #expect(try JSONDecoder().decode(Backdrop.self, from: JSONEncoder().encode(framed)) == framed)
    }

    @Test func everyBundledRusticBackdropIsFramed() throws {
        let url = try #require(Bundle(for: CameraFrameSource.self).url(forResource: "backdrops", withExtension: "json"))
        let backdrops = try BackdropManifest.parse(Data(contentsOf: url))
        let rustic = backdrops.filter { $0.id.hasPrefix("rustic-") }
        #expect(rustic.count == 14)
        #expect(rustic.allSatisfy { $0.fit == .frame })
        #expect(backdrops.filter { !$0.id.hasPrefix("rustic-") }.allSatisfy { $0.fit == .fill })
    }
}
