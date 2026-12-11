import CoreImage
import MetalKit
import SwiftUI

/// The live composited preview, drawn with Metal straight from Core Image (no per-frame `UIImage`).
/// Pulls `provider.previewImage()` at the display rate and aspect-fits it (3:4) on black.
struct LivePreviewView: UIViewRepresentable {
    let provider: any PreviewImageProvider
    let compositor: Compositor

    func makeCoordinator() -> PreviewRenderer {
        PreviewRenderer(provider: provider, compositor: compositor)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: compositor.device)
        view.framebufferOnly = false             // Core Image writes into the drawable texture.
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = Constants.Camera.previewFramesPerSecond
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.isOpaque = true
        view.delegate = context.coordinator
        view.accessibilityLabel = "Live camera preview"
        if compositor.device == nil {
            AppLog.compositing.error("No Metal device; live preview cannot draw")
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}
}

/// Renders preview frames into an `MTKView` with the shared Core Image context.
final class PreviewRenderer: NSObject, MTKViewDelegate {
    private let provider: any PreviewImageProvider
    private let compositor: Compositor
    private let commandQueue: MTLCommandQueue?
    private var loggedFailure = false

    init(provider: any PreviewImageProvider, compositor: Compositor) {
        self.provider = provider
        self.compositor = compositor
        self.commandQueue = compositor.device?.makeCommandQueue()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable, let commandBuffer = commandQueue?.makeCommandBuffer() else { return }
        let size = view.drawableSize
        let image = (provider.previewImage().map { Self.fitted($0, into: size) } ?? CIImage.empty())
            .composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)))
        let destination = Self.destination(for: drawable.texture, commandBuffer: commandBuffer)
        do {
            try compositor.context.startTask(toRender: image, to: destination)
        } catch {
            logOnce(error)
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// A render destination whose row 0 is the top of the texture (Metal's layout), so
    /// Core Image's bottom-left-origin image appears upright.
    static func destination(for texture: MTLTexture, commandBuffer: MTLCommandBuffer?) -> CIRenderDestination {
        let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: commandBuffer)
        destination.isFlipped = true
        return destination
    }

    /// Aspect-fits `image` (origin `.zero`) centred in a canvas of `size`.
    static func fitted(_ image: CIImage, into size: CGSize) -> CIImage {
        let target = aspectFitRect(for: image.extent.size, in: CGRect(origin: .zero, size: size))
        return Compositor.scaled(image, to: target)
    }

    private func logOnce(_ error: Error) {
        guard !loggedFailure else { return }
        loggedFailure = true
        AppLog.compositing.error("Preview render failed: \(error.localizedDescription, privacy: .public)")
    }
}
