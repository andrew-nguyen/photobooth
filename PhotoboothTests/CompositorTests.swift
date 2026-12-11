import CoreImage
import Metal
import Testing
@testable import Photobooth

struct CompositorTests {
    let compositor = Compositor()
    typealias Support = ImageTestSupport

    @Test func cropsPortraitFrameTo3x4() {
        let crop = Compositor.centeredCrop(of: CGRect(x: 0, y: 0, width: 1080, height: 1920), aspectRatio: 3.0 / 4.0)
        #expect(crop == CGRect(x: 0, y: 240, width: 1080, height: 1440))
    }

    @Test func cropsLandscapeFrameTo3x4() {
        let crop = Compositor.centeredCrop(of: CGRect(x: 0, y: 0, width: 1920, height: 1080), aspectRatio: 3.0 / 4.0)
        #expect(crop == CGRect(x: 555, y: 0, width: 810, height: 1080))
    }

    @Test func outputIs3x4AtOrigin() {
        let frame = Support.solid(.red, CGRect(x: 0, y: 0, width: 1080, height: 1920))
        #expect(compositor.photo(from: frame).extent == CGRect(x: 0, y: 0, width: 1080, height: 1440))
        let offset = Support.solid(.red, CGRect(x: 100, y: 50, width: 1920, height: 1080))
        #expect(compositor.photo(from: offset).extent == CGRect(x: 0, y: 0, width: 810, height: 1080))
    }

    @Test func photoIsTheRawFrameMirroredWithNothingReplaced() {
        let frame = Support.solid(.red, CGRect(x: 0, y: 0, width: 150, height: 400))
            .composited(over: Support.solid(.blue, CGRect(x: 0, y: 0, width: 300, height: 400)))
        let plain = compositor.photo(from: frame, mirrored: false)
        #expect(Support.isRed(Support.pixel(of: plain, at: CGPoint(x: 10, y: 200))))
        #expect(Support.isBlue(Support.pixel(of: plain, at: CGPoint(x: 290, y: 200))))
        let mirrored = compositor.photo(from: frame, mirrored: true)
        #expect(Support.isBlue(Support.pixel(of: mirrored, at: CGPoint(x: 10, y: 200))))
        #expect(Support.isRed(Support.pixel(of: mirrored, at: CGPoint(x: 290, y: 200))))
    }

    @Test func rendersUIImageOfSameSize() throws {
        let frame = Support.solid(.red, CGRect(x: 0, y: 0, width: 1080, height: 1920))
        let output = compositor.photo(from: frame)
        let image = try compositor.renderUIImage(output)
        #expect(image.cgImage?.width == 1080)
        #expect(image.cgImage?.height == 1440)
    }

    @Test func previewDestinationKeepsImageUpright() throws {
        let device = try #require(compositor.device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 4, height: 4, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        // Red on top (high y in Core Image), blue at the bottom.
        let image = Support.solid(.red, CGRect(x: 0, y: 2, width: 4, height: 2))
            .composited(over: Support.solid(.blue, CGRect(x: 0, y: 0, width: 4, height: 4)))
        let destination = PreviewRenderer.destination(for: texture, commandBuffer: nil)
        try compositor.context.startTask(toRender: image, to: destination).waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: 4 * 4 * 4)
        texture.getBytes(&bytes, bytesPerRow: 16, from: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0)
        let topRow = Array(bytes[0..<4])        // BGRA
        let bottomRow = Array(bytes[48..<52])
        #expect(topRow[2] > 200 && topRow[0] < 60, "top row should be red, got \(topRow)")
        #expect(bottomRow[0] > 200 && bottomRow[2] < 60, "bottom row should be blue, got \(bottomRow)")
    }

    @Test func fittedPreviewIsCentred() {
        let image = Support.solid(.red, CGRect(x: 0, y: 0, width: 300, height: 400))
        let fitted = PreviewRenderer.fitted(image, into: CGSize(width: 1000, height: 1000))
        #expect(fitted.extent.size == CGSize(width: 750, height: 1000))
        #expect(fitted.extent.midX == 500)
    }
}

struct SimulatedFrameSourceTests {
    typealias Support = ImageTestSupport

    @Test func framesArePortraitPersonInARoom() throws {
        let source = SimulatedFrameSource()
        let frame = try source.frame(at: 0)
        #expect(frame.image.extent == CGRect(x: 0, y: 0, width: 1080, height: 1920))
        // Face centre (design space 540, 810 from the top) is skin; the top-left corner is the beige wall.
        let skin = Support.pixel(of: frame.image, at: CGPoint(x: 540, y: 1920 - 810))
        #expect(skin[0] > 200 && skin[1] > 150)
        let wall = Support.pixel(of: frame.image, at: CGPoint(x: 20, y: 1900))
        #expect(wall[0] > 180 && wall[1] > 170 && wall[2] > 150)
        // Torso (blue shirt) reaches the bottom edge.
        let shirt = Support.pixel(of: frame.image, at: CGPoint(x: 540, y: 5))
        #expect(shirt[2] > shirt[0])
    }

    @Test func swayMovesThePerson() throws {
        let source = SimulatedFrameSource()
        let quarter = try source.frame(at: Constants.Simulator.swayPeriod / 4)
        // At peak sway the figure shifts and tilts about its bottom centre.
        let cheek = CGPoint(x: 470 - 540, y: 1920 - 900)   // relative to the pivot (540, 0)
        let tilt = Constants.Simulator.swayTilt
        let face = CGPoint(
            x: 540 + cheek.x * cos(tilt) - cheek.y * sin(tilt) + Constants.Simulator.swayAmplitude,
            y: cheek.x * sin(tilt) + cheek.y * cos(tilt))
        #expect(Support.pixel(of: quarter.image, at: face)[0] > 200)
    }

    @Test func samplePhotoIsThePlainSceneCroppedTo3x4() throws {
        let frame = try SimulatedFrameSource().frame(at: 0)
        let output = Compositor().photo(from: frame.image)
        #expect(output.extent.size == CGSize(width: 1080, height: 1440))
        // The room is still there around the person (nothing replaced).
        let wall = Support.pixel(of: output, at: CGPoint(x: 540, y: 1400))
        #expect(wall[0] > 180 && wall[1] > 170 && wall[2] > 150)
        let face = Support.pixel(of: output, at: CGPoint(x: 540, y: 1440 - (810 - 240)))
        #expect(face[0] > 200 && face[1] > 150)
    }
}
