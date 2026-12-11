import Foundation
import Testing
import UIKit
@testable import Photobooth

struct StripLayoutTests {
    @Test func photosAreLarge3x4WithArtworkAroundThem() {
        let layout = StripLayout(frameCount: 3)
        #expect(layout.frameWidth >= 800)
        #expect(abs(layout.frameWidth / layout.frameHeight - Constants.Compositing.photoAspectRatio) < 0.001)
        #expect(layout.frameRect(at: 0) == CGRect(x: 170, y: 320, width: 840, height: 1120))
        #expect(layout.frameRect(at: 1).minY == CGFloat(320 + 1120 + 90))
        // A taller top margin than the sides, so the top of the artwork shows.
        #expect(layout.topMargin > layout.sideMargin)
    }

    @Test(arguments: 1...6)
    func canvasSizeAddsUp(count: Int) {
        let layout = StripLayout(frameCount: count)
        let expectedHeight = 320 + CGFloat(count) * 1120 + CGFloat(count - 1) * 90 + 90 + 300 + 150
        #expect(layout.canvasSize == CGSize(width: 1180, height: expectedHeight))
        #expect(layout.frameRects.count == count)
        #expect(layout.footerRect.minY == (layout.frameRects.last?.maxY ?? 0) + layout.footerGap)
        #expect(layout.footerRect.maxY == layout.canvasSize.height - layout.bottomMargin)
        #expect(layout.footerRect.width == layout.frameWidth)
    }

    @Test(arguments: 1...6)
    func photosKeylinesAndFooterStayInsideTheCanvas(count: Int) {
        let layout = StripLayout(frameCount: count)
        let canvas = layout.canvasRect
        let keyline = Constants.Strip.keylineWidth
        for rect in layout.frameRects + [layout.footerRect] {
            #expect(canvas.contains(rect.insetBy(dx: -keyline, dy: -keyline)))
        }
    }

    @Test func photosDoNotOverlapAndLeaveVisibleGaps() {
        let rects = StripLayout(frameCount: 6).frameRects
        for (a, b) in zip(rects, rects.dropFirst()) {
            #expect(b.minY - a.maxY > 2 * Constants.Strip.keylineWidth)
        }
    }

    @Test func zeroFramesIsTreatedAsOne() {
        #expect(StripLayout(frameCount: 0).frameCount == 1)
    }

    @Test func aspectHelpers() {
        let target = CGRect(x: 0, y: 0, width: 300, height: 400)
        #expect(aspectFillRect(for: CGSize(width: 400, height: 300), in: target).height == 400)
        let fit = aspectFitRect(for: CGSize(width: 400, height: 300), in: target)
        #expect(fit.width == 300 && fit.height == 225 && fit.midY == 200)
    }
}

struct StripComposerTests {
    private let red = FakePhotoCapturer.solidImage(size: CGSize(width: 300, height: 400), color: .red)
    private let greenArt = FakePhotoCapturer.solidImage(size: CGSize(width: 1536, height: 2048), color: .green)

    /// RGBA at a UIKit (top-left origin) point of the strip.
    private func pixel(_ strip: UIImage, _ point: CGPoint) throws -> [UInt8] {
        let image = CIImage(cgImage: try #require(strip.cgImage))
        return ImageTestSupport.pixel(of: image, at: CGPoint(x: point.x, y: image.extent.height - point.y))
    }

    @Test(arguments: [1, 3, 6])
    func outputSizeMatchesLayout(count: Int) {
        let photos = Array(repeating: red, count: count)
        let strip = StripComposer().compose(photos: photos, eventName: "Gala", date: Date(), background: greenArt)
        let expected = StripLayout(frameCount: count).canvasSize
        #expect(strip.size == expected)
        #expect(strip.scale == 1)
        #expect(strip.cgImage?.width == Int(expected.width))
        #expect(strip.cgImage?.height == Int(expected.height))
    }

    @Test func backgroundFillsTheCanvasAndPhotosSitOnTop() throws {
        let strip = StripComposer().compose(photos: [red], eventName: "Gala", date: Date(), background: greenArt)
        let layout = StripLayout(frameCount: 1)
        #expect(ImageTestSupport.isGreen(try pixel(strip, CGPoint(x: 5, y: 5))))
        #expect(ImageTestSupport.isGreen(try pixel(strip, CGPoint(x: layout.canvasSize.width - 5, y: layout.canvasSize.height - 5))))
        let frame = layout.frameRect(at: 0)
        #expect(ImageTestSupport.isRed(try pixel(strip, CGPoint(x: frame.midX, y: frame.midY))))
        // White keyline just outside the photo.
        let keyline = try pixel(strip, CGPoint(x: frame.minX - Constants.Strip.keylineWidth / 2, y: frame.midY))
        #expect(keyline.allSatisfy { $0 > 240 })
    }

    @Test func footerIsAWhitePlateOverTheArtwork() throws {
        let strip = StripComposer().compose(photos: [red], eventName: "", date: Date(), background: greenArt)
        let footer = StripLayout(frameCount: 1).footerRect
        let corner = try pixel(strip, CGPoint(x: footer.minX + footer.width * 0.1, y: footer.minY + 10))
        #expect(corner.prefix(3).allSatisfy { $0 > 240 })
    }

    @Test func missingBackgroundFallsBackToTheGradient() throws {
        let strip = StripComposer().compose(photos: [red], eventName: "Gala", date: Date(), background: nil)
        let corner = try pixel(strip, CGPoint(x: 5, y: 5))
        let gradientCorner = try pixel(GradientBackdrop.uiImage(), CGPoint(x: 5, y: 5))
        #expect(!corner.prefix(3).allSatisfy { $0 > 240 }, "must not be a blank white strip")
        for channel in 0..<3 { #expect(abs(Int(corner[channel]) - Int(gradientCorner[channel])) < 20) }
    }

    @Test func emptyBackgroundImageFallsBackToo() throws {
        let strip = StripComposer().compose(photos: [red], eventName: "Gala", date: Date(), background: UIImage())
        #expect(strip.size == StripLayout(frameCount: 1).canvasSize)
        #expect(!(try pixel(strip, CGPoint(x: 5, y: 5))).prefix(3).allSatisfy { $0 > 240 })
    }

    @Test func longEventNamesShrinkToFitWithinLimits() {
        let width = Constants.Strip.frameWidth - 2 * Constants.Strip.footerTextInset
        #expect(StripComposer.nameFont(for: "Gala", fitting: width).pointSize == Constants.Strip.eventNameFontSize)
        let long = StripComposer.nameFont(for: "Maya’s 30th Birthday Celebration", fitting: width)
        #expect(long.pointSize < Constants.Strip.eventNameFontSize)
        #expect(long.pointSize >= Constants.Strip.eventNameMinFontSize)
    }

    @Test func dateIsLongFormat() {
        let composer = StripComposer(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
        let date = Date(timeIntervalSince1970: 1_796_860_800)   // 2026-12-10 UTC
        #expect(composer.formattedDate(date) == "December 10, 2026")
    }
}
