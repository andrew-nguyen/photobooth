import CoreImage
import UIKit
@testable import Photobooth

/// Shared helpers for reading pixels in tests.
enum ImageTestSupport {
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// RGBA (0–255) of the pixel at `point` in Core Image coordinates (bottom-left origin).
    static func pixel(of image: CIImage, at point: CGPoint) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        context.render(
            image, toBitmap: &bytes, rowBytes: 4,
            bounds: CGRect(x: point.x, y: point.y, width: 1, height: 1),
            format: .RGBA8, colorSpace: nil)
        return bytes
    }

    static func solid(_ color: CIColor, _ rect: CGRect) -> CIImage {
        CIImage(color: color).cropped(to: rect)
    }

    static func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[1] < 60 && p[2] < 60 }
    static func isGreen(_ p: [UInt8]) -> Bool { p[1] > 200 && p[0] < 60 && p[2] < 60 }
    static func isBlue(_ p: [UInt8]) -> Bool { p[2] > 200 && p[0] < 60 && p[1] < 60 }

    /// JPEG data of a solid image of `size` pixels.
    static func jpeg(size: CGSize) -> Data {
        FakePhotoCapturer.solidImage(size: size, color: .orange).jpegData(compressionQuality: 0.8) ?? Data()
    }
}
