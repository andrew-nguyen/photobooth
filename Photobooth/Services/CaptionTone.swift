import UIKit

/// Whether the caption is drawn in white or near-black, chosen from the artwork behind it.
enum CaptionTone: Equatable, Sendable {
    case lightText
    case darkText

    /// Picks whichever of white and near-black has the higher WCAG contrast against a background
    /// of this relative luminance (0 = black, 1 = white).
    init(backgroundLuminance: Double) {
        let luminance = backgroundLuminance.clamped(to: 0...1)
        let whiteContrast = 1.05 / (luminance + 0.05)
        let inkContrast = (luminance + 0.05) / (Constants.Caption.inkLuminance + 0.05)
        self = inkContrast > whiteContrast ? .darkText : .lightText
    }

    var textColor: UIColor {
        switch self {
        case .lightText: .white
        case .darkText: UIColor(white: Constants.Caption.inkWhite, alpha: 1)
        }
    }

    /// The opposite tone, for the outline and shadow.
    var contrastColor: UIColor {
        switch self {
        case .lightText: .black
        case .darkText: .white
        }
    }
}

/// Measures how bright a piece of artwork is behind a given part of the strip.
enum BackgroundLuminance {
    /// Mean relative luminance of `image` (as drawn in `imageRect`) inside `region`, both in the
    /// same coordinate space. `nil` if the artwork can't be sampled.
    static func mean(of image: UIImage, drawnIn imageRect: CGRect, region: CGRect) -> Double? {
        mean(in: region) { image.draw(in: imageRect) }
    }

    /// Mean relative luminance inside `region` of whatever `draw` paints (in `region`'s coordinate
    /// space, into the current UIKit context). `nil` if it can't be sampled.
    static func mean(in region: CGRect, draw: () -> Void) -> Double? {
        let width = Constants.Caption.toneSampleWidth
        let height = Constants.Caption.toneSampleHeight
        guard region.width > 0, region.height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Flip to UIKit's top-left origin, then map `region` onto the whole sample.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / region.width, y: -CGFloat(height) / region.height)
        context.translateBy(x: -region.minX, y: -region.minY)
        UIGraphicsPushContext(context)
        draw()
        UIGraphicsPopContext()
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var total = 0.0
        for index in 0..<(width * height) {
            let offset = index * 4
            total += 0.2126 * linear(pixels[offset]) + 0.7152 * linear(pixels[offset + 1]) + 0.0722 * linear(pixels[offset + 2])
        }
        return total / Double(width * height)
    }

    /// sRGB channel value to linear light.
    private static func linear(_ channel: UInt8) -> Double {
        let value = Double(channel) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
