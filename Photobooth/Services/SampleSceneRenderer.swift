import UIKit

/// Draws the simulator's stand-in camera scene with Core Graphics: a plain room and, on a
/// separate transparent layer, a head-and-shoulders figure. Rendered once; `SimulatedFrameSource`
/// sways the figure in front of the room.
struct SampleSceneRenderer {
    /// Rendered layers. All share the same pixel size.
    struct Scene {
        let room: CGImage
        let person: CGImage
    }

    let size: CGSize

    init(size: CGSize = CGSize(width: Constants.Simulator.frameWidth, height: Constants.Simulator.frameHeight)) {
        self.size = size
    }

    /// Renders both layers. Returns `nil` only if Core Graphics fails to produce an image.
    func render() -> Scene? {
        guard let room = image(opaque: true, draw: drawRoom),
              let person = image(opaque: false, draw: drawPerson)
        else {
            AppLog.camera.error("Sample scene rendering failed")
            return nil
        }
        return Scene(room: room, person: person)
    }

    private func image(opaque: Bool, draw: (CGContext) -> Void) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }.cgImage
    }

    // MARK: - Room (top-left origin; drawn in a 1080×1920 portrait design space, scaled to `size`)
    //
    // The compositor keeps the centred 3:4 band (y 240…1680 in design space), so the head
    // sits about 40% down that band and the torso fills its lower part, as a real guest would.

    private var unit: CGFloat { size.width / 1080 }

    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit)
    }

    private func drawRoom(in context: CGContext) {
        fill(context, rect(0, 0, 1080, 1920), color: UIColor(red: 0.86, green: 0.81, blue: 0.72, alpha: 1))
        fill(context, rect(0, 1560, 1080, 360), color: UIColor(red: 0.55, green: 0.40, blue: 0.28, alpha: 1))
        fill(context, rect(0, 1548, 1080, 16), color: UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 1))
        drawWindow(in: context)
        drawPicture(in: context)
        drawPlant(in: context)
    }

    private func drawWindow(in context: CGContext) {
        fill(context, rect(70, 300, 320, 420), color: .white)
        fill(context, rect(88, 318, 284, 384), color: UIColor(red: 0.62, green: 0.80, blue: 0.95, alpha: 1))
        fill(context, rect(222, 318, 16, 384), color: .white)
        fill(context, rect(88, 502, 284, 16), color: .white)
        fill(context, rect(50, 720, 360, 24), color: UIColor(red: 0.95, green: 0.93, blue: 0.88, alpha: 1))
    }

    private func drawPicture(in context: CGContext) {
        fill(context, rect(730, 360, 270, 210), color: UIColor(red: 0.35, green: 0.24, blue: 0.16, alpha: 1))
        fill(context, rect(750, 380, 230, 170), color: UIColor(red: 0.98, green: 0.88, blue: 0.60, alpha: 1))
        context.setFillColor(UIColor(red: 0.36, green: 0.58, blue: 0.40, alpha: 1).cgColor)
        context.move(to: CGPoint(x: 750 * unit, y: 550 * unit))
        context.addLine(to: CGPoint(x: 840 * unit, y: 440 * unit))
        context.addLine(to: CGPoint(x: 910 * unit, y: 500 * unit))
        context.addLine(to: CGPoint(x: 980 * unit, y: 460 * unit))
        context.addLine(to: CGPoint(x: 980 * unit, y: 550 * unit))
        context.fillPath()
    }

    private func drawPlant(in context: CGContext) {
        context.setFillColor(UIColor(red: 0.30, green: 0.55, blue: 0.32, alpha: 1).cgColor)
        for (x, y, w, h) in [(900.0, 1180.0, 120.0, 240.0), (960.0, 1130.0, 110.0, 280.0), (860.0, 1240.0, 110.0, 180.0)] {
            context.fillEllipse(in: rect(x, y, w, h))
        }
        fill(context, rect(880, 1400, 170, 120), color: UIColor(red: 0.76, green: 0.42, blue: 0.30, alpha: 1))
    }

    // MARK: - Person

    private struct Palette {
        let shirt, skin, hair, eyes, mouth: UIColor

        static let color = Palette(
            shirt: UIColor(red: 0.16, green: 0.38, blue: 0.70, alpha: 1),
            skin: UIColor(red: 0.93, green: 0.76, blue: 0.62, alpha: 1),
            hair: UIColor(red: 0.28, green: 0.18, blue: 0.12, alpha: 1),
            eyes: UIColor(red: 0.15, green: 0.12, blue: 0.10, alpha: 1),
            mouth: UIColor(red: 0.70, green: 0.25, blue: 0.25, alpha: 1)
        )
    }

    private func drawPerson(in context: CGContext) {
        let palette = Palette.color
        // Shoulders and torso: a wide rounded shape running off the bottom edge.
        fill(context, rect(485, 950, 110, 150), color: palette.skin)       // neck (under the shirt)
        let torso = UIBezierPath(roundedRect: rect(190, 1060, 700, 1000), cornerRadius: 240 * unit)
        palette.shirt.setFill()
        torso.fill()
        context.setFillColor(palette.skin.cgColor)
        context.fillEllipse(in: rect(400, 640, 280, 340))                 // face
        context.fillEllipse(in: rect(380, 780, 44, 80))                   // ears
        context.fillEllipse(in: rect(656, 780, 44, 80))
        drawHair(in: context, palette: palette)
        drawFace(in: context, palette: palette)
        let collar = UIBezierPath()
        collar.move(to: CGPoint(x: 480 * unit, y: 1072 * unit))
        collar.addLine(to: CGPoint(x: 540 * unit, y: 1150 * unit))
        collar.addLine(to: CGPoint(x: 600 * unit, y: 1072 * unit))
        collar.lineWidth = 10 * unit
        UIColor.white.setStroke()
        collar.stroke()
    }

    private func drawHair(in context: CGContext, palette: Palette) {
        context.setFillColor(palette.hair.cgColor)
        context.fillEllipse(in: rect(390, 610, 300, 150))
        context.fillEllipse(in: rect(380, 670, 70, 170))
        context.fillEllipse(in: rect(630, 670, 70, 170))
    }

    private func drawFace(in context: CGContext, palette: Palette) {
        context.setFillColor(palette.eyes.cgColor)
        context.fillEllipse(in: rect(475, 795, 34, 40))
        context.fillEllipse(in: rect(571, 795, 34, 40))
        let smile = UIBezierPath(
            arcCenter: CGPoint(x: 540 * unit, y: 880 * unit), radius: 55 * unit,
            startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: true)
        smile.lineWidth = 12 * unit
        smile.lineCapStyle = .round
        palette.mouth.setStroke()
        smile.stroke()
    }

    private func fill(_ context: CGContext, _ rect: CGRect, color: UIColor) {
        context.setFillColor(color.cgColor)
        context.fill(rect)
    }
}
