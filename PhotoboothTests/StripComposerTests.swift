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

    @Test(arguments: [(1, 0), (2, 100), (3, 200), (9, 200), (0, 0)])
    func eachExtraTitleLineMakesTheStripTaller(lines: Int, extra: Int) {
        let layout = StripLayout(frameCount: 3, titleLineCount: lines)
        #expect(layout.canvasSize == CGSize(width: 1180, height: 4400 + CGFloat(extra)))
        #expect(layout.footerRect.height == 300 + CGFloat(extra))
        #expect(layout.footerRect.maxY == layout.canvasSize.height - layout.bottomMargin)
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

    @Test func captionHasNoPanelBehindIt() throws {
        let strip = StripComposer().compose(photos: [red], eventName: "", date: Date(), background: greenArt)
        let footer = StripLayout(frameCount: 1).footerRect
        for point in [CGPoint(x: footer.minX + 10, y: footer.minY + 10), CGPoint(x: footer.maxX - 10, y: footer.maxY - 10)] {
            #expect(ImageTestSupport.isGreen(try pixel(strip, point)), "the artwork must show right behind the caption")
        }
    }

    /// Brightest and darkest luminance-ish values along a row through the first title line.
    private func titleRowExtremes(_ strip: UIImage) throws -> (min: Int, max: Int) {
        let footer = StripLayout(frameCount: 1).footerRect
        let row = footer.midY - 40
        let values = try stride(from: footer.minX + 60, to: footer.maxX - 60, by: 3).map { x -> Int in
            let p = try pixel(strip, CGPoint(x: x, y: row))
            return (Int(p[0]) + Int(p[1]) + Int(p[2])) / 3
        }
        return (values.min() ?? 0, values.max() ?? 0)
    }

    @Test func textIsWhiteWithADarkOutlineOnDarkArtwork() throws {
        let dark = FakePhotoCapturer.solidImage(size: CGSize(width: 300, height: 400), color: UIColor(white: 0.25, alpha: 1))
        let strip = StripComposer().compose(photos: [red], eventName: "MMMMMMMM", date: Date(), background: dark)
        let extremes = try titleRowExtremes(strip)
        #expect(extremes.max > 240, "white letters")
        #expect(extremes.min < 30, "dark outline")
    }

    @Test func textIsDarkWithALightOutlineOnLightArtwork() throws {
        let light = FakePhotoCapturer.solidImage(size: CGSize(width: 300, height: 400), color: UIColor(white: 0.75, alpha: 1))
        let strip = StripComposer().compose(photos: [red], eventName: "MMMMMMMM", date: Date(), background: light)
        let extremes = try titleRowExtremes(strip)
        #expect(extremes.min < 60, "near-black letters")
        #expect(extremes.max > 240, "light outline")
    }

    @Test func eachTitleLineMakesTheStripTaller() {
        let composer = StripComposer()
        let one = composer.compose(photos: [red], eventName: "Gala", date: Date(), background: greenArt)
        let two = composer.compose(photos: [red], eventName: "Gala\n\nNight\n", date: Date(), background: greenArt)
        #expect(two.size.height == one.size.height + Constants.Strip.titleLineHeight)
        #expect(composer.canvasSize(photoCount: 1, eventName: "Gala\nNight", font: .system) == two.size)
    }

    @Test(arguments: CaptionFont.allCases)
    func everyFontComposes(font: CaptionFont) {
        let strip = StripComposer().compose(photos: [red], eventName: "Gala", date: Date(), font: font, background: greenArt, scale: 1)
        #expect(strip.size == StripLayout(frameCount: 1).canvasSize)
    }

    @Test func previewScaleRendersASmallerImageOfTheSameLayout() {
        let strip = StripComposer().compose(photos: [red], eventName: "Gala", date: Date(), font: .system, background: greenArt, scale: 0.5)
        let full = StripLayout(frameCount: 1).canvasSize
        #expect(strip.size == full)
        #expect(strip.cgImage?.width == Int(full.width / 2))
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

    @Test func longTitlesShrinkThenWrapWithinLimits() {
        let width = StripComposer.titleWidth
        let composer = StripComposer()
        let short = composer.caption(eventName: "Gala", date: Date(), font: .system).fittedTitle(width: width)
        #expect(short == CaptionTitleLayout(lines: ["Gala"], fontSize: Constants.Strip.eventNameFontSize))
        let long = composer.caption(eventName: "Grandma and Grandpa's Fiftieth Wedding Anniversary Celebration Weekend",
                                    date: Date(), font: .system).fittedTitle(width: width)
        #expect(long.fontSize == Constants.Strip.eventNameMinFontSize)
        #expect((2...Constants.Strip.maxTitleLines).contains(long.lines.count))
    }

    @Test func dateIsLongFormat() {
        let composer = StripComposer(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
        let date = Date(timeIntervalSince1970: 1_796_860_800)   // 2026-12-10 UTC
        #expect(composer.formattedDate(date) == "December 10, 2026")
    }
}

struct CaptionToneTests {
    @Test(arguments: [(0.0, CaptionTone.lightText), (0.1, .lightText), (0.3, .darkText), (0.9, .darkText), (7.0, .darkText)])
    func toneFollowsBackgroundBrightness(luminance: Double, expected: CaptionTone) {
        #expect(CaptionTone(backgroundLuminance: luminance) == expected)
    }

    @Test func outlineIsTheOppositeTone() {
        #expect(CaptionTone.lightText.textColor == .white)
        #expect(CaptionTone.lightText.contrastColor == .black)
        #expect(CaptionTone.darkText.contrastColor == .white)
    }

    @Test func luminanceIsMeasuredOnlyInsideTheRegion() throws {
        // Top half white, bottom half black, drawn into a 100×200 rect.
        let size = CGSize(width: 10, height: 20)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 10, width: 10, height: 10))
        }
        let drawn = CGRect(x: 0, y: 0, width: 100, height: 200)
        let top = try #require(BackgroundLuminance.mean(of: image, drawnIn: drawn, region: CGRect(x: 0, y: 0, width: 100, height: 90)))
        let bottom = try #require(BackgroundLuminance.mean(of: image, drawnIn: drawn, region: CGRect(x: 0, y: 110, width: 100, height: 90)))
        let all = try #require(BackgroundLuminance.mean(of: image, drawnIn: drawn, region: drawn))
        #expect(top > 0.95)
        #expect(bottom < 0.05)
        #expect(abs(all - 0.5) < 0.1)
        #expect(BackgroundLuminance.mean(of: image, drawnIn: drawn, region: .zero) == nil)
    }
}
