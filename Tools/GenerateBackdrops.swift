#!/usr/bin/env swift
//
// GenerateBackdrops.swift
//
// Procedurally renders the bundled photobooth backdrops (vector shapes only:
// no text, emoji, system symbols or logos) and writes:
//
//   Photobooth/Resources/backdrop-<id>.jpg   1536x2048 (3:4 portrait), JPEG quality 0.85
//   Photobooth/Resources/backdrops.json      manifest: [{ id, name, category, file }]
//
// Usage (from the repo root, macOS only):
//
//   swift Tools/GenerateBackdrops.swift                     # render everything
//   swift Tools/GenerateBackdrops.swift --only nye-midnight,halloween-night
//
// Output is deterministic: every backdrop uses a random generator seeded from
// its id, and the film grain uses a fixed seed.
//
// Composition rule: guests stand in the centre, so every detail layer is drawn
// through a "calm centre" mask and scattered elements avoid an elliptical
// person zone. The centre stays soft and mid-toned so faces read well.
//

import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

// MARK: - Canvas

let W = 1536
let H = 2048
let WF = CGFloat(W)
let HF = CGFloat(H)
let fullRect = CGRect(x: 0, y: 0, width: WF, height: HF)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let ciContext = CIContext(options: [.outputColorSpace: sRGB, .cacheIntermediates: false])
let twoPi = CGFloat.pi * 2
let jpegQuality: CGFloat = 0.85

/// Person zone (top-left origin, portrait): guests fill the lower two-thirds,
/// heads roughly 35-45% from the top.
let personCenter = CGPoint(x: WF * 0.5, y: HF * 0.7)
let personRadii = CGSize(width: WF * 0.36, height: HF * 0.42)

// MARK: - Random

final class RNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    convenience init(_ text: String) {
        var h: UInt64 = 0xcbf29ce484222325
        for b in text.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        self.init(seed: h)
    }
    func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    func unit() -> CGFloat { CGFloat(Double(next() >> 11) / Double(UInt64(1) << 53)) }
    func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
    func int(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
    func pick<T>(_ a: [T]) -> T { a[int(a.count)] }
    func chance(_ p: CGFloat) -> Bool { unit() < p }
    func sign() -> CGFloat { chance(0.5) ? 1 : -1 }
}

// MARK: - Color

struct RGBA {
    var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat
    init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(_ hex: UInt32, _ a: CGFloat = 1) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
        self.a = a
    }
    func alpha(_ v: CGFloat) -> RGBA { RGBA(r: r, g: g, b: b, a: v) }
    func mix(_ o: RGBA, _ t: CGFloat) -> RGBA {
        RGBA(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t, a: a + (o.a - a) * t)
    }
    func lighter(_ t: CGFloat) -> RGBA { mix(RGBA(r: 1, g: 1, b: 1, a: a), t) }
    func darker(_ t: CGFloat) -> RGBA { mix(RGBA(r: 0, g: 0, b: 0, a: a), t) }
    var cg: CGColor { CGColor(colorSpace: sRGB, components: [r, g, b, a])! }
}

let white = RGBA(0xFFFFFF)
let black = RGBA(0x000000)

typealias Stops = [(CGFloat, RGBA)]

func gradient(_ stops: Stops) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: stops.map { $0.1.cg } as CFArray, locations: stops.map { $0.0 })!
}

// MARK: - Math helpers

func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func clamp01(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func dir(_ a: CGFloat) -> CGPoint { CGPoint(x: cos(a), y: sin(a)) }
func add(_ p: CGPoint, _ d: CGPoint, _ s: CGFloat = 1) -> CGPoint { CGPoint(x: p.x + d.x * s, y: p.y + d.y * s) }

func personDistance(_ p: CGPoint) -> CGFloat {
    let dx = (p.x - personCenter.x) / personRadii.width
    let dy = (p.y - personCenter.y) / personRadii.height
    return sqrt(dx * dx + dy * dy)
}

/// Random point weighted away from the person zone. `avoid` 0...1, `topBias`
/// > 0 favours the top of the frame, `yMax` limits the vertical range.
func edgePoint(_ rng: RNG, avoid: CGFloat = 1, topBias: CGFloat = 0, yMin: CGFloat = 0, yMax: CGFloat = 1,
               margin: CGFloat = 0) -> CGPoint {
    for _ in 0..<400 {
        let p = P(rng.range(-margin, WF + margin), rng.range(HF * yMin, HF * yMax))
        var w = smoothstep(0.85, 1.3, personDistance(p))
        w = 1 - avoid * (1 - w)
        w *= 1 - topBias * clamp01(p.y / HF)
        if rng.unit() < w { return p }
    }
    return P(rng.chance(0.5) ? WF * 0.06 : WF * 0.94, rng.range(HF * yMin, HF * yMax))
}

// MARK: - Contexts, layers, masks

func makeCanvas() -> CGContext {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 16, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: HF)
    ctx.scaleBy(x: 1, y: -1)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    return ctx
}

/// Undo the y-flip so CGImages (rendered from flipped canvases) draw upright.
func unflip(_ c: CGContext) {
    c.translateBy(x: 0, y: HF)
    c.scaleBy(x: 1, y: -1)
}

func blurred(_ img: CGImage, _ sigma: CGFloat) -> CGImage {
    let ci = CIImage(cgImage: img)
    let out = ci.clampedToExtent().applyingGaussianBlur(sigma: Double(sigma)).cropped(to: ci.extent)
    return ciContext.createCGImage(out, from: ci.extent, format: .RGBA16, colorSpace: sRGB)!
}

/// Draws into an offscreen layer, optionally blurs it (depth of field), adds a
/// screen-blended glow, and composites it through an optional grayscale mask.
func layer(_ ctx: CGContext, blur: CGFloat = 0, alpha: CGFloat = 1, blend: CGBlendMode = .normal,
           mask: CGImage? = nil, glow: CGFloat = 0, glowAlpha: CGFloat = 0.8, _ draw: (CGContext) -> Void) {
    let l = makeCanvas()
    draw(l)
    guard var img = l.makeImage() else { fatalError("layer image failed") }
    if blur > 0 { img = blurred(img, blur) }
    let glowImg = glow > 0 ? blurred(img, glow) : nil
    ctx.saveGState()
    unflip(ctx)
    if let m = mask { ctx.clip(to: fullRect, mask: m) }
    if let g = glowImg {
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        ctx.setAlpha(alpha * glowAlpha)
        ctx.draw(g, in: fullRect)
        ctx.restoreGState()
    }
    ctx.setAlpha(alpha)
    ctx.setBlendMode(blend)
    ctx.draw(img, in: fullRect)
    ctx.restoreGState()
}

func makeMask(_ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.translateBy(x: 0, y: HF)
    ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

/// White everywhere, fading to `inner` inside an ellipse around the guests.
func calmMask(inner: CGFloat, cx: CGFloat = 0.5, cy: CGFloat = 0.66, rx: CGFloat = 0.4, ry: CGFloat = 0.44,
              hold: CGFloat = 0.55) -> CGImage {
    makeMask { c in
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(fullRect)
        c.translateBy(x: WF * cx, y: HF * cy)
        c.scaleBy(x: WF * rx, y: HF * ry)
        let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(),
                           colorComponents: [inner, 1, inner, 1, 1, 1], locations: [0, hold, 1], count: 3)!
        c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1.25,
                             options: [.drawsAfterEndLocation])
    }
}

let calmStrong = calmMask(inner: 0.0)
let calmMedium = calmMask(inner: 0.25)
let calmSoft = calmMask(inner: 0.5)

// MARK: - Fill helpers

func fill(_ c: CGContext, _ path: CGPath, _ color: RGBA) {
    c.addPath(path)
    c.setFillColor(color.cg)
    c.fillPath()
}

func stroke(_ c: CGContext, _ path: CGPath, _ color: RGBA, _ width: CGFloat) {
    c.addPath(path)
    c.setStrokeColor(color.cg)
    c.setLineWidth(width)
    c.strokePath()
}

func fillLinear(_ c: CGContext, _ path: CGPath?, _ stops: Stops, _ from: CGPoint, _ to: CGPoint) {
    c.saveGState()
    if let path = path { c.addPath(path); c.clip() }
    c.drawLinearGradient(gradient(stops), start: from, end: to,
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}

func fillRadial(_ c: CGContext, _ path: CGPath?, _ stops: Stops, center: CGPoint, radius: CGFloat,
                sy: CGFloat = 1, extend: Bool = true) {
    c.saveGState()
    if let path = path { c.addPath(path); c.clip() }
    c.translateBy(x: center.x, y: center.y)
    c.scaleBy(x: 1, y: sy)
    c.drawRadialGradient(gradient(stops), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius,
                         options: extend ? [.drawsAfterEndLocation] : [])
    c.restoreGState()
}

/// Soft gaussian-like light spot.
func glowSpot(_ c: CGContext, _ p: CGPoint, _ radius: CGFloat, _ color: RGBA, _ a: CGFloat, sy: CGFloat = 1) {
    let stops: Stops = [(0, color.alpha(a)), (0.2, color.alpha(a * 0.62)), (0.45, color.alpha(a * 0.24)),
                        (0.7, color.alpha(a * 0.07)), (1, color.alpha(0))]
    fillRadial(c, nil, stops, center: p, radius: radius, sy: sy, extend: false)
}

func strokeGradient(_ c: CGContext, _ path: CGPath, _ width: CGFloat, _ stops: Stops, _ from: CGPoint, _ to: CGPoint) {
    c.saveGState()
    c.addPath(path)
    c.setLineWidth(width)
    c.replacePathWithStrokedPath()
    c.clip()
    c.drawLinearGradient(gradient(stops), start: from, end: to,
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}

func verticalBackground(_ c: CGContext, _ stops: Stops) {
    fillLinear(c, nil, stops, P(0, 0), P(0, HF))
}

/// Mid-tone light behind the guests so faces separate from the background.
func centerLight(_ c: CGContext, _ color: RGBA, _ a: CGFloat, cy: CGFloat = 0.52, r: CGFloat = 0.55) {
    glowSpot(c, P(WF * 0.5, HF * cy), WF * r, color, a, sy: 0.85)
}

// MARK: - Finishing (vignette + grain)

let grainImage: CGImage = {
    let rng = RNG(seed: 0x6A1C_2D4F)
    var bytes = [UInt8](repeating: 128, count: W * H)
    var i = 0
    while i < W * H {
        let v = rng.next()
        var k = 0
        while k < 4 && i < W * H {
            let a = Int((v >> UInt64(k * 16)) & 0xFF)
            let b = Int((v >> UInt64(k * 16 + 8)) & 0xFF)
            bytes[i] = UInt8((a + b) / 2)
            i += 1
            k += 1
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: W,
                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}()

let softGrain: CGImage = blurred(grainImage, 0.7)

func vignette(_ c: CGContext, _ strength: CGFloat, _ color: RGBA = black) {
    c.saveGState()
    c.translateBy(x: WF / 2, y: HF / 2)
    c.scaleBy(x: 1, y: HF / WF)
    let stops: Stops = [(0, color.alpha(0)), (0.5, color.alpha(0)), (0.78, color.alpha(strength * 0.45)),
                        (1, color.alpha(strength))]
    c.drawRadialGradient(gradient(stops), startCenter: .zero, startRadius: 0, endCenter: .zero,
                         endRadius: WF * 0.72, options: [.drawsAfterEndLocation])
    c.restoreGState()
}

func finish(_ c: CGContext, vignetteStrength: CGFloat, vignetteColor: RGBA = black, grain: CGFloat = 0.05) {
    vignette(c, vignetteStrength, vignetteColor)
    c.saveGState()
    unflip(c)
    c.setBlendMode(.overlay)
    c.setAlpha(grain)
    c.draw(softGrain, in: fullRect)
    c.restoreGState()
}

// MARK: - Shape library (unit paths, y-down)

func place(_ path: CGPath, _ p: CGPoint, _ s: CGFloat, rot: CGFloat = 0, sx: CGFloat = 1, sy: CGFloat = 1) -> CGPath {
    var t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: rot).scaledBy(x: s * sx, y: s * sy)
    return path.copy(using: &t)!
}

func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
}

func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, rot: CGFloat = 0) -> CGPath {
    place(CGPath(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2), transform: nil), c, 1, rot: rot, sx: rx, sy: ry)
}

let heartPath: CGPath = {
    let p = CGMutablePath()
    p.move(to: P(0, 0.52))
    p.addCurve(to: P(-0.52, -0.08), control1: P(-0.18, 0.34), control2: P(-0.52, 0.16))
    p.addCurve(to: P(0, -0.28), control1: P(-0.52, -0.46), control2: P(-0.08, -0.56))
    p.addCurve(to: P(0.52, -0.08), control1: P(0.08, -0.56), control2: P(0.52, -0.46))
    p.addCurve(to: P(0, 0.52), control1: P(0.52, 0.16), control2: P(0.18, 0.34))
    p.closeSubpath()
    return p
}()

func starPath(points: Int, inner: CGFloat) -> CGPath {
    let p = CGMutablePath()
    for i in 0..<(points * 2) {
        let r: CGFloat = i % 2 == 0 ? 1 : inner
        let a = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / CGFloat(points)
        let pt = P(cos(a) * r, sin(a) * r)
        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    p.closeSubpath()
    return p
}

let star5 = starPath(points: 5, inner: 0.45)

let sparklePath: CGPath = {
    let p = CGMutablePath()
    let k: CGFloat = 0.1
    p.move(to: P(0, -1))
    p.addQuadCurve(to: P(1, 0), control: P(k, -k))
    p.addQuadCurve(to: P(0, 1), control: P(k, k))
    p.addQuadCurve(to: P(-1, 0), control: P(-k, k))
    p.addQuadCurve(to: P(0, -1), control: P(-k, -k))
    p.closeSubpath()
    return p
}()

/// Egg, narrow end up, spans y -1...1.
let eggPath: CGPath = {
    let p = CGMutablePath()
    p.move(to: P(0, -1))
    p.addCurve(to: P(0.74, 0.18), control1: P(0.44, -1), control2: P(0.74, -0.42))
    p.addCurve(to: P(0, 1), control1: P(0.74, 0.68), control2: P(0.42, 1))
    p.addCurve(to: P(-0.74, 0.18), control1: P(-0.42, 1), control2: P(-0.74, 0.68))
    p.addCurve(to: P(0, -1), control1: P(-0.74, -0.42), control2: P(-0.44, -1))
    p.closeSubpath()
    return p
}()

/// Almond / petal pointing up, spans y -1...1, half-width 0.5.
let almondPath: CGPath = {
    let p = CGMutablePath()
    p.move(to: P(0, -1))
    p.addQuadCurve(to: P(0, 1), control: P(1, 0))
    p.addQuadCurve(to: P(0, -1), control: P(-1, 0))
    p.closeSubpath()
    return p
}()

/// Flame / teardrop, tip at y -1, base at y 0.5.
let flamePath: CGPath = {
    let p = CGMutablePath()
    p.move(to: P(0, -1))
    p.addCurve(to: P(0.42, 0.12), control1: P(0.12, -0.55), control2: P(0.42, -0.28))
    p.addCurve(to: P(0, 0.5), control1: P(0.42, 0.38), control2: P(0.22, 0.5))
    p.addCurve(to: P(-0.42, 0.12), control1: P(-0.22, 0.5), control2: P(-0.42, 0.38))
    p.addCurve(to: P(0, -1), control1: P(-0.42, -0.28), control2: P(-0.12, -0.55))
    p.closeSubpath()
    return p
}()

let hexagramPath: CGPath = {
    let p = CGMutablePath()
    for flip in [CGFloat(1), -1] {
        for i in 0..<3 {
            let a = -CGFloat.pi / 2 * flip + CGFloat(i) * twoPi / 3
            let pt = P(cos(a), sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
    }
    return p
}()

let batPath: CGPath = {
    // Right half, mirrored for the left. Slight overlap at x<0 avoids a seam.
    let half = CGMutablePath()
    half.move(to: P(-0.03, -0.12))
    half.addLine(to: P(0.05, -0.12))
    half.addLine(to: P(0.08, -0.3))
    half.addLine(to: P(0.12, -0.1))
    half.addCurve(to: P(0.58, -0.32), control1: P(0.28, -0.12), control2: P(0.42, -0.34))
    half.addCurve(to: P(1.0, -0.16), control1: P(0.76, -0.32), control2: P(0.9, -0.26))
    half.addQuadCurve(to: P(0.78, 0.06), control: P(0.86, -0.06))
    half.addQuadCurve(to: P(0.56, 0.02), control: P(0.67, -0.04))
    half.addQuadCurve(to: P(0.36, 0.2), control: P(0.44, 0.06))
    half.addQuadCurve(to: P(0.18, 0.1), control: P(0.26, 0.08))
    half.addQuadCurve(to: P(0.0, 0.3), control: P(0.1, 0.22))
    half.addLine(to: P(-0.03, 0.3))
    half.closeSubpath()
    let full = CGMutablePath()
    full.addPath(half)
    full.addPath(half, transform: CGAffineTransform(scaleX: -1, y: 1))
    return full
}()

func polarPath(samples: Int, from a0: CGFloat, to a1: CGFloat, close: CGPoint?, _ r: (CGFloat) -> CGFloat) -> CGPath {
    let p = CGMutablePath()
    for i in 0...samples {
        let a = lerp(a0, a1, CGFloat(i) / CGFloat(samples))
        let rr = r(a)
        let pt = P(cos(a) * rr, sin(a) * rr)
        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    if let c = close { p.addLine(to: c) }
    p.closeSubpath()
    return p
}

let mapleLobes: [(CGFloat, CGFloat)] = [(0, 1.0), (0.95, 0.88), (-0.95, 0.88), (1.85, 0.58), (-1.85, 0.58)]
let maplePath: CGPath = polarPath(samples: 220, from: -CGFloat.pi / 2 - 2.55, to: -CGFloat.pi / 2 + 2.55,
                                   close: P(0, 0.1)) { a in
    let rel = a + CGFloat.pi / 2
    var bump: CGFloat = 0
    for (pos, len) in mapleLobes {
        let d = (rel - pos) / 0.3
        bump = max(bump, len * exp(-d * d))
    }
    return 0.3 + 0.7 * bump + 0.045 * abs(sin(a * 16))
}

let oakPath: CGPath = {
    let p = CGMutablePath()
    let n = 120
    var right: [CGPoint] = []
    for i in 0...n {
        let s = CGFloat(i) / CGFloat(n)
        let env = pow(sin(CGFloat.pi * min(1, s * 1.08)), 0.75)
        let w = env * (0.2 + 0.12 * cos(s * twoPi * 3.5))
        right.append(P(w, -1 + 2 * s))
    }
    p.move(to: right[0])
    for pt in right.dropFirst() { p.addLine(to: pt) }
    for pt in right.reversed() { p.addLine(to: P(-pt.x, pt.y)) }
    p.closeSubpath()
    return p
}()

// MARK: - Motifs

func sparkle(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, glow: CGFloat = 0.45, rot: CGFloat = 0) {
    glowSpot(c, p, s * 1.6, color, glow)
    fill(c, place(sparklePath, p, s, rot: rot), color)
    fill(c, circle(p, s * 0.09), white.alpha(0.95))
}

func bokeh(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: RGBA, _ a: CGFloat) {
    fillRadial(c, circle(p, r), [(0, color.alpha(a * 0.75)), (0.8, color.alpha(a * 0.9)), (0.93, color.alpha(a * 1.25)),
                                  (1, color.alpha(a * 0.6))], center: p, radius: r)
}

func bokehField(_ c: CGContext, _ rng: RNG, count: Int, rMin: CGFloat, rMax: CGFloat, colors: [RGBA],
                aMin: CGFloat, aMax: CGFloat, avoid: CGFloat = 0.9, topBias: CGFloat = 0, yMax: CGFloat = 1) {
    for _ in 0..<count {
        let p = edgePoint(rng, avoid: avoid, topBias: topBias, yMax: yMax, margin: rMax * 0.5)
        bokeh(c, p, rng.range(rMin, rMax), rng.pick(colors), rng.range(aMin, aMax))
    }
}

func glitter(_ c: CGContext, _ rng: RNG, count: Int, colors: [RGBA], rMin: CGFloat, rMax: CGFloat,
             avoid: CGFloat = 1, topBias: CGFloat = 0) {
    for _ in 0..<count {
        let p = edgePoint(rng, avoid: avoid, topBias: topBias)
        fill(c, circle(p, rng.range(rMin, rMax)), rng.pick(colors).alpha(rng.range(0.5, 1)))
    }
}

func firework(_ c: CGContext, _ center: CGPoint, _ radius: CGFloat, _ color: RGBA, _ tip: RGBA, _ rng: RNG,
              rays: Int = 64) {
    glowSpot(c, center, radius * 0.55, color, 0.28)
    for i in 0..<rays {
        let a = CGFloat(i) / CGFloat(rays) * twoPi + rng.range(-0.04, 0.04)
        let len = radius * rng.range(0.7, 1.0)
        let steps = 18
        var prev = add(center, dir(a), len * 0.16)
        for s in 1..<steps {
            let t = CGFloat(s) / CGFloat(steps - 1)
            let rr = len * (0.16 + 0.84 * t)
            let pt = P(center.x + cos(a) * rr, center.y + sin(a) * rr + t * t * radius * 0.1)
            c.move(to: prev)
            c.addLine(to: pt)
            c.setStrokeColor(color.mix(tip, t * t).alpha(0.18 + 0.82 * t).cg)
            c.setLineWidth(radius * (0.003 + 0.01 * t))
            c.strokePath()
            prev = pt
        }
        fill(c, circle(prev, radius * rng.range(0.009, 0.015)), tip)
        if rng.chance(0.35) {
            let q = add(prev, dir(rng.range(0, twoPi)), radius * rng.range(0.03, 0.1))
            fill(c, circle(q, radius * 0.006), tip.alpha(0.8))
        }
    }
}

func lightBeams(_ c: CGContext, origin: CGPoint, angles: [CGFloat], spread: CGFloat, length: CGFloat,
                _ color: RGBA, _ a: CGFloat) {
    for ang in angles {
        let p = CGMutablePath()
        p.move(to: origin)
        p.addLine(to: add(origin, dir(ang - spread), length))
        p.addLine(to: add(origin, dir(ang + spread), length))
        p.closeSubpath()
        fillLinear(c, p, [(0, color.alpha(a)), (1, color.alpha(0))], origin, add(origin, dir(ang), length))
    }
}

func heart(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat = 0, shine: Bool = true) {
    let path = place(heartPath, p, s, rot: rot)
    fillLinear(c, path, [(0, color.lighter(0.18)), (1, color.darker(0.22))], P(p.x - s * 0.4, p.y - s * 0.5),
               P(p.x + s * 0.3, p.y + s * 0.5))
    if shine {
        c.saveGState()
        c.addPath(path)
        c.clip()
        let hp = add(p, P(-s * 0.24, -s * 0.2).applying(CGAffineTransform(rotationAngle: rot)))
        glowSpot(c, hp, s * 0.3, white, 0.55, sy: 0.75)
        c.restoreGState()
    }
}

func shamrock(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat) {
    let stem = CGMutablePath()
    stem.move(to: P(0, 0))
    stem.addQuadCurve(to: P(0.18, 0.95), control: P(0.02, 0.6))
    stroke(c, place(stem, p, s, rot: rot), color.darker(0.25), s * 0.07)
    for i in 0..<3 {
        let a = rot + CGFloat(i) * twoPi / 3
        // heart with its point at the centre, lobes outward
        var t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: a).scaledBy(x: s * 0.95, y: s * 0.95)
            .translatedBy(x: 0, y: -0.52)
        let leaf = heartPath.copy(using: &t)!
        let out = add(p, dir(a - CGFloat.pi / 2), s * 0.55)
        fillRadial(c, leaf, [(0, color.lighter(0.22)), (0.6, color), (1, color.darker(0.3))], center: out, radius: s * 0.7)
        let vein = CGMutablePath()
        vein.move(to: p)
        vein.addLine(to: add(p, dir(a - CGFloat.pi / 2), s * 0.62))
        stroke(c, vein, color.lighter(0.4).alpha(0.45), s * 0.03)
    }
}

func snowflake(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat, width: CGFloat, variant: Int) {
    let path = CGMutablePath()
    for i in 0..<6 {
        let a = rot + CGFloat(i) * twoPi / 6
        let d = dir(a)
        path.move(to: p)
        path.addLine(to: add(p, d, s))
        let branches: [(CGFloat, CGFloat)] = variant % 3 == 0 ? [(0.35, 0.3), (0.62, 0.24), (0.84, 0.14)]
            : variant % 3 == 1 ? [(0.5, 0.36), (0.78, 0.2)] : [(0.3, 0.18), (0.55, 0.32), (0.8, 0.18)]
        for (pos, len) in branches {
            let base = add(p, d, s * pos)
            for side in [CGFloat(-1), 1] {
                path.move(to: base)
                path.addLine(to: add(base, dir(a + side * CGFloat.pi / 3.2), s * len))
            }
        }
        if variant % 2 == 0 {
            let tip = add(p, d, s * 0.2)
            path.move(to: tip)
            path.addLine(to: add(p, dir(a + CGFloat.pi / 3), s * 0.2))
        }
    }
    stroke(c, path, color, width)
    fill(c, circle(p, width * 0.9), color)
}

struct Seg { let a: CGPoint; let b: CGPoint; let w: CGFloat; let depth: Int }

func growBranch(_ rng: RNG, from p: CGPoint, angle: CGFloat, len: CGFloat, width: CGFloat, depth: Int, maxDepth: Int,
                spread: CGFloat, decay: CGFloat, upPull: CGFloat = 0, into segs: inout [Seg]) {
    let wob = rng.range(-0.22, 0.22)
    var a = angle + wob
    a += (-CGFloat.pi / 2 - a) * upPull
    let end = add(p, dir(a), len)
    segs.append(Seg(a: p, b: end, w: width, depth: depth))
    guard depth < maxDepth else { return }
    let n = rng.chance(0.35) ? 3 : 2
    for i in 0..<n {
        let side: CGFloat = n == 2 ? (i == 0 ? -1 : 1) : CGFloat(i - 1)
        let child = a + side * spread * rng.range(0.6, 1.2)
        growBranch(rng, from: end, angle: child, len: len * decay * rng.range(0.75, 1.1), width: width * 0.66,
                   depth: depth + 1, maxDepth: maxDepth, spread: spread, decay: decay, upPull: upPull, into: &segs)
    }
}

func drawSegs(_ c: CGContext, _ segs: [Seg], _ color: RGBA) {
    c.setStrokeColor(color.cg)
    for s in segs {
        c.setLineWidth(max(1.2, s.w))
        c.move(to: s.a)
        let mid = P((s.a.x + s.b.x) / 2 + (s.b.y - s.a.y) * 0.06, (s.a.y + s.b.y) / 2 - (s.b.x - s.a.x) * 0.06)
        c.addQuadCurve(to: s.b, control: mid)
        c.strokePath()
    }
}

// MARK: - Scene helpers

func lantern(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, glow: CGFloat = 0.55, string: Bool = true) {
    let bh = s * 0.84
    let capH = s * 0.16
    if string {
        c.setStrokeColor(RGBA(0x2A0606, 0.85).cg)
        c.setLineWidth(max(2, s * 0.022))
        c.move(to: P(p.x, p.y - bh - capH))
        c.addLine(to: P(p.x, -20))
        c.strokePath()
    }
    glowSpot(c, p, s * 2.8, RGBA(0xFF7A2E), glow)
    let body = ellipse(p, s, bh)
    fillRadial(c, body, [(0, RGBA(0xFFD27A)), (0.3, RGBA(0xF8622E)), (0.72, RGBA(0xC81E24)), (1, RGBA(0x7A0A12))],
               center: P(p.x, p.y + bh * 0.08), radius: s * 1.02, sy: 0.9)
    c.saveGState()
    c.addPath(body)
    c.clip()
    c.setStrokeColor(RGBA(0x6E0A10, 0.4).cg)
    c.setLineWidth(max(1.5, s * 0.02))
    for k in 1...3 {
        let rx = s * CGFloat(k) / 3.6
        c.addEllipse(in: CGRect(x: p.x - rx, y: p.y - bh, width: 2 * rx, height: 2 * bh))
    }
    c.strokePath()
    glowSpot(c, P(p.x - s * 0.45, p.y - bh * 0.45), s * 0.5, white, 0.18)
    c.restoreGState()
    let gold: Stops = [(0, RGBA(0x7A4A0E)), (0.35, RGBA(0xF7D886)), (0.6, RGBA(0xC08A28)), (1, RGBA(0x6A400C))]
    for y in [p.y - bh, p.y + bh] {
        let r = CGRect(x: p.x - s * 0.34, y: y - capH / 2, width: s * 0.68, height: capH)
        fillLinear(c, CGPath(roundedRect: r, cornerWidth: capH * 0.3, cornerHeight: capH * 0.3, transform: nil), gold,
                   P(r.minX, 0), P(r.maxX, 0))
    }
    fill(c, circle(P(p.x, p.y + bh + capH * 1.0), s * 0.06), RGBA(0xE0B04A))
    c.setStrokeColor(RGBA(0xD8282C).cg)
    c.setLineWidth(max(1.2, s * 0.016))
    for i in 0..<11 {
        let o = CGFloat(i - 5)
        c.move(to: P(p.x + o * s * 0.01, p.y + bh + capH * 1.1))
        c.addLine(to: P(p.x + o * s * 0.024, p.y + bh + s * 0.9))
    }
    c.strokePath()
}

func blossom(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat) {
    for i in 0..<5 {
        let a = rot + CGFloat(i) * twoPi / 5
        let petal = ellipse(add(p, dir(a), s * 0.55), s * 0.5, s * 0.42, rot: a)
        fillRadial(c, petal, [(0, color.darker(0.12)), (0.5, color), (1, color.lighter(0.35))], center: p, radius: s * 1.05)
    }
    fill(c, circle(p, s * 0.22), RGBA(0xB0283C))
    for i in 0..<7 {
        let a = rot + CGFloat(i) * twoPi / 7
        let q = add(p, dir(a), s * 0.42)
        c.move(to: p); c.addLine(to: q)
        c.setStrokeColor(RGBA(0xF6D27A, 0.9).cg)
        c.setLineWidth(max(1, s * 0.04))
        c.strokePath()
        fill(c, circle(q, s * 0.07), RGBA(0xFBE39A))
    }
}

func blossomBranch(_ c: CGContext, _ rng: RNG, from p: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat,
                   flower: CGFloat, colors: [RGBA]) {
    var segs: [Seg] = []
    growBranch(rng, from: p, angle: angle, len: length, width: width, depth: 0, maxDepth: 4, spread: 0.55,
               decay: 0.7, into: &segs)
    drawSegs(c, segs, RGBA(0x2B1410))
    for s in segs where s.depth >= 1 {
        let n = s.depth >= 3 ? 2 : 1
        for _ in 0..<n {
            let t = rng.range(0.3, 1.0)
            let q = P(lerp(s.a.x, s.b.x, t), lerp(s.a.y, s.b.y, t))
            if rng.chance(0.25) {
                fill(c, circle(q, flower * 0.3), RGBA(0xE88AA0))
            } else {
                blossom(c, q, flower * rng.range(0.7, 1.1), rng.pick(colors), rot: rng.range(0, twoPi))
            }
        }
    }
}

func pineTree(_ c: CGContext, base: CGPoint, height h: CGFloat, width w: CGFloat, color: RGBA, snow: RGBA?,
              tiers: Int = 6, rng: RNG, irregularSnow: Bool = false) {
    let trunk = CGRect(x: base.x - w * 0.045, y: base.y - h * 0.1, width: w * 0.09, height: h * 0.12)
    fill(c, CGPath(rect: trunk, transform: nil), color.darker(0.4).mix(RGBA(0x2A1A10), 0.4))
    let top = base.y - h
    let usable = h * 0.92
    for i in 0..<tiers {
        let fi = CGFloat(i)
        let tierTop = top + usable * (fi / CGFloat(tiers)) * 0.78
        let tierBottom = top + usable * (fi + 1) / CGFloat(tiers)
        let half = w * 0.5 * (0.28 + 0.72 * (fi + 1) / CGFloat(tiers))
        let path = CGMutablePath()
        path.move(to: P(base.x, tierTop))
        path.addQuadCurve(to: P(base.x + half, tierBottom), control: P(base.x + half * 0.42, tierBottom - (tierBottom - tierTop) * 0.25))
        let teeth = 4 + i
        for j in 1...teeth {
            let x = base.x + half - CGFloat(j) * 2 * half / CGFloat(teeth)
            let droop = (tierBottom - tierTop) * rng.range(0.04, 0.12)
            let mx = x + half / CGFloat(teeth)
            path.addQuadCurve(to: P(x, tierBottom + rng.range(-3, 3)), control: P(mx, tierBottom - droop))
        }
        path.addQuadCurve(to: P(base.x, tierTop), control: P(base.x - half * 0.42, tierBottom - (tierBottom - tierTop) * 0.25))
        path.closeSubpath()
        let shade: Stops = [(0, color.lighter(0.08)), (0.5, color), (1, color.darker(0.35))]
        if let snowC = snow {
            fill(c, path, snowC)
            c.saveGState()
            c.addPath(path)
            c.clip()
            let depth = irregularSnow ? (tierBottom - tierTop) * rng.range(0.025, 0.07)
                : max(3, min(16, (tierBottom - tierTop) * 0.075))
            var t = CGAffineTransform(translationX: 0, y: depth)
            let shifted = path.copy(using: &t)!
            fillLinear(c, shifted, shade, P(base.x - half, 0), P(base.x + half, 0))
            c.restoreGState()
        } else {
            fillLinear(c, path, shade, P(base.x - half, 0), P(base.x + half, 0))
        }
    }
}

func balloon(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, metallic: Bool, rot: CGFloat,
             stringTo: CGPoint?, rng: RNG) {
    let body = place(eggPath, p, s, rot: rot, sx: 0.9, sy: -1)
    let knot = add(p, dir(CGFloat.pi / 2 + rot), s * 1.0)
    if let end = stringTo {
        let path = CGMutablePath()
        path.move(to: knot)
        let mid1 = P(lerp(knot.x, end.x, 0.33) + rng.range(-40, 40), lerp(knot.y, end.y, 0.33))
        let mid2 = P(lerp(knot.x, end.x, 0.66) + rng.range(-40, 40), lerp(knot.y, end.y, 0.66))
        path.addCurve(to: end, control1: mid1, control2: mid2)
        stroke(c, path, white.alpha(0.55), 2.2)
    }
    let hl = P(p.x - s * 0.32, p.y - s * 0.38)
    let stops: Stops = metallic
        ? [(0, white.alpha(1)), (0.12, color.lighter(0.5)), (0.42, color), (0.72, color.darker(0.35)),
           (0.9, color.lighter(0.12)), (1, color.darker(0.45))]
        : [(0, color.lighter(0.5)), (0.28, color.lighter(0.12)), (0.72, color), (1, color.darker(0.32))]
    fillRadial(c, body, stops, center: hl, radius: s * 1.75)
    c.saveGState()
    c.addPath(body)
    c.clip()
    glowSpot(c, add(p, P(s * 0.42, s * 0.45)), s * 0.6, color.lighter(0.3), 0.35)
    fill(c, ellipse(P(p.x - s * 0.4, p.y - s * 0.42), s * 0.09, s * 0.2, rot: 0.6), white.alpha(metallic ? 0.85 : 0.55))
    c.restoreGState()
    let k = CGMutablePath()
    k.move(to: add(knot, P(0, -s * 0.03)))
    k.addLine(to: add(knot, P(-s * 0.07, s * 0.09)))
    k.addLine(to: add(knot, P(s * 0.07, s * 0.09)))
    k.closeSubpath()
    fill(c, k, color.darker(0.25))
}

func cloud(_ c: CGContext, _ p: CGPoint, _ w: CGFloat, rng: RNG, shade: RGBA) {
    var circles: [(CGPoint, CGFloat)] = []
    let n = 6
    for i in 0..<n {
        let t = CGFloat(i) / CGFloat(n - 1)
        let r = w * (0.12 + 0.16 * sin(CGFloat.pi * t)) * rng.range(0.85, 1.15)
        circles.append((P(p.x - w * 0.42 + w * 0.84 * t, p.y - r * 0.55), r))
    }
    let path = CGMutablePath()
    for (cp, r) in circles { path.addPath(circle(cp, r)) }
    path.addRoundedRect(in: CGRect(x: p.x - w * 0.46, y: p.y - w * 0.08, width: w * 0.92, height: w * 0.12),
                        cornerWidth: w * 0.06, cornerHeight: w * 0.06)
    fillLinear(c, path, [(0, white), (0.6, white), (1, shade)], P(0, p.y - w * 0.4), P(0, p.y + w * 0.05))
}

func rose(_ c: CGContext, _ p: CGPoint, _ R: CGFloat, _ base: RGBA, rng: RNG) {
    glowSpot(c, add(p, P(R * 0.08, R * 0.12)), R * 1.5, black, 0.5)
    let rings: [(Int, CGFloat)] = [(6, 1.0), (5, 0.8), (5, 0.62), (4, 0.45), (3, 0.3), (3, 0.18)]
    for (k, ring) in rings.enumerated() {
        let rot0 = rng.range(0, twoPi)
        let r = R * ring.1
        let tone = base.lighter(CGFloat(k) * 0.03).darker(k == 0 ? 0.18 : 0)
        for i in 0..<ring.0 {
            let a = rot0 + CGFloat(i) / CGFloat(ring.0) * twoPi
            let petal = ellipse(add(p, dir(a), r * 0.4), r * 0.62, r * 0.52, rot: a + CGFloat.pi / 2)
            fillRadial(c, petal, [(0, tone.darker(0.8)), (0.5, tone.darker(0.45)), (0.86, tone), (1, tone.lighter(0.32))],
                       center: p, radius: r * 1.02)
            stroke(c, petal, tone.lighter(0.35).alpha(0.35), max(1, R * 0.01))
        }
    }
    let spiral = CGMutablePath()
    for i in 0...60 {
        let t = CGFloat(i) / 60
        let a = t * twoPi * 2.2
        let pt = add(p, dir(a), R * 0.15 * t)
        if i == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
    }
    stroke(c, spiral, base.darker(0.6).alpha(0.8), max(1.5, R * 0.025))
}

func leaf(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat, slim: CGFloat = 0.55) {
    let path = place(almondPath, p, s, rot: rot, sx: slim)
    let tip = add(p, dir(rot - CGFloat.pi / 2), s)
    let baseP = add(p, dir(rot + CGFloat.pi / 2), s)
    fillLinear(c, path, [(0, color.lighter(0.2)), (1, color.darker(0.3))], tip, baseP)
    let v = CGMutablePath()
    v.move(to: baseP)
    v.addLine(to: tip)
    stroke(c, v, color.lighter(0.35).alpha(0.5), max(1, s * 0.04))
}

func diya(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, rng: RNG) {
    let flameBase = P(p.x, p.y - s * 0.12)
    glowSpot(c, P(p.x, p.y - s * 0.6), s * 3.6, RGBA(0xFFA040), 0.5)
    let bowl = CGMutablePath()
    bowl.move(to: P(p.x - s, p.y))
    bowl.addCurve(to: P(p.x + s, p.y), control1: P(p.x - s * 0.85, p.y + s * 0.8), control2: P(p.x + s * 0.85, p.y + s * 0.8))
    bowl.closeSubpath()
    fillLinear(c, bowl, [(0, RGBA(0xD0682E)), (1, RGBA(0x6A2410))], P(0, p.y), P(0, p.y + s * 0.6))
    for i in 0..<7 {
        let t = CGFloat(i) / 6
        let x = p.x - s * 0.6 + s * 1.2 * t
        let y = p.y + s * 0.28 + s * 0.12 * sin(CGFloat.pi * t)
        fill(c, circle(P(x, y), s * 0.05), RGBA(0xF6C64A))
    }
    fill(c, ellipse(p, s, s * 0.17), RGBA(0x9A4220))
    fill(c, ellipse(P(p.x, p.y + s * 0.01), s * 0.82, s * 0.11), RGBA(0x3A160A))
    let flame = place(flamePath, P(flameBase.x, flameBase.y - s * 0.1), s * 0.42, sx: 0.9)
    fillRadial(c, flame, [(0, white), (0.25, RGBA(0xFFF1A8)), (0.6, RGBA(0xFFB03A)), (1, RGBA(0xE0501A))],
               center: P(flameBase.x, flameBase.y - s * 0.05), radius: s * 0.5)
    glowSpot(c, P(flameBase.x, flameBase.y - s * 0.25), s * 0.8, RGBA(0xFFD27A), 0.5)
}

func rangoli(_ c: CGContext, _ p: CGPoint, _ R: CGFloat, squash: CGFloat, rng: RNG) {
    let pal = [RGBA(0xD62C7A), RGBA(0xF28C28), RGBA(0xF7C631), RGBA(0x1FA59A), RGBA(0x7B3FA0), RGBA(0xFFF3E0)]
    c.saveGState()
    c.translateBy(x: p.x, y: p.y)
    c.scaleBy(x: 1, y: squash)
    let o = CGPoint.zero
    fill(c, circle(o, R), pal[4].darker(0.2))
    fill(c, circle(o, R * 0.97), pal[0])
    let rings: [(Int, CGFloat, CGFloat, Int)] = [(24, 0.86, 0.16, 2), (18, 0.68, 0.17, 3), (12, 0.5, 0.17, 1),
                                                 (10, 0.33, 0.14, 5), (8, 0.18, 0.1, 2)]
    for (k, ring) in rings.enumerated() {
        fill(c, circle(o, R * (ring.1 + ring.2 * 0.6)), pal[(k + 4) % pal.count].darker(0.1))
        for i in 0..<ring.0 {
            let a = CGFloat(i) / CGFloat(ring.0) * twoPi + (k % 2 == 0 ? 0 : CGFloat.pi / CGFloat(ring.0))
            let petal = place(almondPath, add(o, dir(a), R * ring.1), R * ring.2, rot: a + CGFloat.pi / 2, sx: 0.8)
            fill(c, petal, pal[ring.3])
            fill(c, place(almondPath, add(o, dir(a), R * ring.1), R * ring.2 * 0.5, rot: a + CGFloat.pi / 2, sx: 0.7),
                 pal[(ring.3 + 2) % pal.count])
        }
        for i in 0..<(ring.0 * 2) {
            let a = CGFloat(i) / CGFloat(ring.0 * 2) * twoPi
            fill(c, circle(add(o, dir(a), R * (ring.1 + ring.2 * 1.08)), R * 0.012), pal[5])
        }
    }
    fill(c, circle(o, R * 0.08), pal[2])
    c.restoreGState()
}

func marigold(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: RGBA, rot: CGFloat) {
    let ruffle = place(starPath(points: 14, inner: 0.82), p, r, rot: rot)
    fillRadial(c, ruffle, [(0, color.lighter(0.25)), (0.6, color), (1, color.darker(0.3))],
               center: P(p.x - r * 0.25, p.y - r * 0.3), radius: r * 1.3)
    let inner = place(starPath(points: 10, inner: 0.75), p, r * 0.55, rot: rot + 0.3)
    fill(c, inner, color.darker(0.12).alpha(0.6))
}

/// Points along a hanging swag (parabolic approximation of a catenary).
func swag(from a: CGPoint, to b: CGPoint, sag: CGFloat, spacing: CGFloat) -> [CGPoint] {
    let length = hypot(b.x - a.x, b.y - a.y) + sag
    let n = max(2, Int(length / spacing))
    return (0...n).map { i in
        let t = CGFloat(i) / CGFloat(n)
        return P(lerp(a.x, b.x, t), lerp(a.y, b.y, t) + 4 * sag * t * (1 - t))
    }
}

func pumpkin(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, face: Bool) {
    glowSpot(c, P(p.x, p.y + s * 0.7), s * 1.3, black, 0.5, sy: 0.25)
    let lobes: [(CGFloat, CGFloat, CGFloat)] = [(-0.52, 0.5, 0.72), (0.52, 0.5, 0.72), (-0.27, 0.56, 0.86),
                                                (0.27, 0.56, 0.86), (0, 0.56, 1.0)]
    let base = RGBA(0xF07A1A)
    for (dx, rx, shade) in lobes {
        let lc = P(p.x + dx * s, p.y)
        let col = base.darker(1 - shade)
        fillRadial(c, ellipse(lc, rx * s, s * 0.72),
                   [(0, col.lighter(0.2)), (0.55, col), (1, col.darker(0.45))],
                   center: P(lc.x - s * 0.1, lc.y - s * 0.2), radius: s * 0.85)
    }
    let stem = CGMutablePath()
    stem.move(to: P(p.x - s * 0.07, p.y - s * 0.62))
    stem.addQuadCurve(to: P(p.x + s * 0.12, p.y - s * 0.98), control: P(p.x - s * 0.04, p.y - s * 0.9))
    stem.addLine(to: P(p.x + s * 0.2, p.y - s * 0.92))
    stem.addQuadCurve(to: P(p.x + s * 0.09, p.y - s * 0.6), control: P(p.x + s * 0.06, p.y - s * 0.82))
    stem.closeSubpath()
    fillLinear(c, stem, [(0, RGBA(0x6B7A35)), (1, RGBA(0x2E3A16))], P(p.x - s * 0.1, 0), P(p.x + s * 0.2, 0))
    guard face else { return }
    let glowC = RGBA(0xFFD45A)
    glowSpot(c, P(p.x, p.y + s * 0.05), s * 0.9, RGBA(0xFF9A2A), 0.35)
    let f = CGMutablePath()
    for side in [CGFloat(-1), 1] {
        f.move(to: P(p.x + side * s * 0.16, p.y - s * 0.3))
        f.addLine(to: P(p.x + side * s * 0.36, p.y - s * 0.06))
        f.addLine(to: P(p.x + side * s * 0.06, p.y - s * 0.08))
        f.closeSubpath()
    }
    f.move(to: P(p.x, p.y - s * 0.02))
    f.addLine(to: P(p.x + s * 0.07, p.y + s * 0.1))
    f.addLine(to: P(p.x - s * 0.07, p.y + s * 0.1))
    f.closeSubpath()
    f.move(to: P(p.x - s * 0.44, p.y + s * 0.18))
    let teeth: [CGFloat] = [-0.3, -0.18, -0.04, 0.1, 0.24, 0.36]
    f.addQuadCurve(to: P(p.x + s * 0.44, p.y + s * 0.18), control: P(p.x, p.y + s * 0.62))
    for (i, tx) in teeth.reversed().enumerated() {
        f.addLine(to: P(p.x + tx * s, p.y + s * (i % 2 == 0 ? 0.3 : 0.22)))
    }
    f.closeSubpath()
    fillRadial(c, f, [(0, white.mix(glowC, 0.4)), (0.5, glowC), (1, RGBA(0xF08A1A))],
               center: P(p.x, p.y + s * 0.05), radius: s * 0.6)
}

func menorah(_ c: CGContext, base: CGPoint, width w: CGFloat) {
    let metal: Stops = [(0, RGBA(0x7D8796)), (0.3, RGBA(0xF2F5FA)), (0.55, RGBA(0x9EA8B8)), (0.8, RGBA(0xE6EBF2)),
                        (1, RGBA(0x6E7787))]
    let armY = base.y - w * 0.5
    let spacing = w / 8.6
    let arms = CGMutablePath()
    for k in 1...4 {
        let r = spacing * CGFloat(k)
        arms.addArc(center: P(base.x, armY), radius: r, startAngle: 0, endAngle: CGFloat.pi, clockwise: false)
        arms.move(to: P(base.x + spacing * CGFloat(k + 1), armY))
    }
    let stem = CGMutablePath()
    stem.move(to: P(base.x, armY - w * 0.06))
    stem.addLine(to: P(base.x, base.y - w * 0.06))
    strokeGradient(c, stem, w * 0.03, metal, P(base.x - w * 0.02, 0), P(base.x + w * 0.02, 0))
    for k in 1...4 {
        let r = spacing * CGFloat(k)
        let arc = CGMutablePath()
        arc.addArc(center: P(base.x, armY), radius: r, startAngle: 0, endAngle: CGFloat.pi, clockwise: false)
        strokeGradient(c, arc, w * 0.018, metal, P(base.x - r, 0), P(base.x + r, 0))
    }
    let foot = CGMutablePath()
    foot.move(to: P(base.x - w * 0.16, base.y))
    foot.addQuadCurve(to: P(base.x - w * 0.02, base.y - w * 0.08), control: P(base.x - w * 0.04, base.y - w * 0.01))
    foot.addLine(to: P(base.x + w * 0.02, base.y - w * 0.08))
    foot.addQuadCurve(to: P(base.x + w * 0.16, base.y), control: P(base.x + w * 0.04, base.y - w * 0.01))
    foot.closeSubpath()
    fillLinear(c, foot, metal, P(base.x - w * 0.16, 0), P(base.x + w * 0.16, 0))
    var cups: [CGPoint] = []
    for k in -4...4 where k != 0 { cups.append(P(base.x + spacing * CGFloat(k), armY)) }
    cups.append(P(base.x, armY - w * 0.08))
    for cp in cups {
        let cup = CGRect(x: cp.x - w * 0.028, y: cp.y - w * 0.03, width: w * 0.056, height: w * 0.03)
        fillLinear(c, CGPath(roundedRect: cup, cornerWidth: w * 0.008, cornerHeight: w * 0.008, transform: nil), metal,
                   P(cup.minX, 0), P(cup.maxX, 0))
        let candle = CGRect(x: cp.x - w * 0.012, y: cp.y - w * 0.15, width: w * 0.024, height: w * 0.12)
        fillLinear(c, CGPath(rect: candle, transform: nil), [(0, RGBA(0xC9D8F2)), (0.5, white), (1, RGBA(0xA9BEE4))],
                   P(candle.minX, 0), P(candle.maxX, 0))
        let fp = P(cp.x, cp.y - w * 0.175)
        glowSpot(c, fp, w * 0.14, RGBA(0xFFC864), 0.5)
        fillRadial(c, place(flamePath, fp, w * 0.032, sx: 0.85),
                   [(0, white), (0.4, RGBA(0xFFE9A0)), (1, RGBA(0xFF9A3A))], center: P(fp.x, fp.y + w * 0.008),
                   radius: w * 0.035)
    }
}

func confettiPiece(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rng: RNG) {
    let kind = rng.int(5)
    let rot = rng.range(0, twoPi)
    let flip = max(0.25, abs(cos(rng.range(0, twoPi))))
    let shaded = color.darker((1 - flip) * 0.35)
    switch kind {
    case 0, 1:
        let r = CGRect(x: -s, y: -s * 0.5, width: 2 * s, height: s)
        var t = CGAffineTransform(translationX: p.x, y: p.y).rotated(by: rot).scaledBy(x: 1, y: flip)
        fill(c, CGPath(rect: r, transform: &t), shaded)
    case 2:
        fill(c, ellipse(p, s * 0.7, s * 0.7 * flip, rot: rot), shaded)
    case 3:
        let path = CGMutablePath()
        path.move(to: P(-s * 1.2, 0))
        path.addCurve(to: P(s * 1.2, 0), control1: P(-s * 0.4, -s * 1.1), control2: P(s * 0.4, s * 1.1))
        stroke(c, place(path, p, 1, rot: rot), shaded, s * 0.45)
    default:
        fill(c, place(star5, p, s * 0.9, rot: rot), shaded)
    }
}

func streamer(_ c: CGContext, from a: CGPoint, to b: CGPoint, curls: CGFloat, amp: CGFloat, width: CGFloat,
              _ color: RGBA) {
    let path = CGMutablePath()
    let len = hypot(b.x - a.x, b.y - a.y)
    let u = P((b.x - a.x) / len, (b.y - a.y) / len)
    let v = P(-u.y, u.x)
    for i in 0...240 {
        let t = CGFloat(i) / 240
        let ph = t * twoPi * curls
        let along = len * t + amp * 0.9 * sin(ph)
        let across = amp * cos(ph) - amp
        let pt = P(a.x + u.x * along + v.x * across, a.y + u.y * along + v.y * across)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
    }
    var t = CGAffineTransform(translationX: 2, y: 3)
    stroke(c, path.copy(using: &t)!, color.darker(0.45).alpha(0.6), width)
    stroke(c, path, color, width)
    stroke(c, path, color.lighter(0.35).alpha(0.5), width * 0.3)
}

// MARK: - Backdrops

struct Backdrop {
    let id: String
    let name: String
    let category: String
    let draw: (CGContext, RNG) -> Void
}

// ---------- Holidays ----------

func drawNewYear(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x070A22)), (0.45, RGBA(0x16173A)), (1, RGBA(0x2A2136))])
    glowSpot(c, P(WF * 0.5, HF * 1.05), WF * 0.75, RGBA(0xC69548), 0.45, sy: 0.6)
    centerLight(c, RGBA(0x5A5478), 0.55)
    let golds = [RGBA(0xF3D08A), RGBA(0xE8B860), RGBA(0xFFF1C9), RGBA(0xD9A24A)]
    layer(c, blur: 22, mask: calmMedium) { l in
        bokehField(l, rng, count: 70, rMin: 40, rMax: 110, colors: golds, aMin: 0.12, aMax: 0.32, avoid: 0.85)
    }
    layer(c, blur: 3, blend: .screen, mask: calmMedium, glow: 18, glowAlpha: 1.0) { l in
        let bursts: [(CGFloat, CGFloat, CGFloat, RGBA, RGBA)] = [
            (0.14, 0.2, 300, RGBA(0xE8B860), RGBA(0xFFF3D0)), (0.86, 0.17, 330, RGBA(0xF3D08A), white),
            (0.5, 0.07, 190, RGBA(0xE7A86A), RGBA(0xFFE6C8)), (0.33, 0.06, 130, RGBA(0xFFE2A0), white),
            (0.68, 0.09, 150, RGBA(0xD9A24A), RGBA(0xFFF1C9)), (0.05, 0.56, 170, RGBA(0xE8B860), white),
            (0.96, 0.52, 190, RGBA(0xEFC27A), white)]
        for b in bursts { firework(l, P(WF * b.0, HF * b.1), b.2, b.3, b.4, rng) }
    }
    layer(c, blur: 0, mask: calmStrong, glow: 6, glowAlpha: 0.9) { l in
        for _ in 0..<90 {
            let p = edgePoint(rng, avoid: 1, topBias: 0.3)
            confettiPiece(l, p, rng.range(6, 13), rng.pick(golds).darker(rng.range(0, 0.3)), rng: rng)
        }
        for _ in 0..<14 { sparkle(l, edgePoint(rng, avoid: 1, topBias: 0.4), rng.range(14, 34), RGBA(0xFFF1C9)) }
    }
    finish(c, vignetteStrength: 0.55)
}

func drawLunarNewYear(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x4E0710)), (0.5, RGBA(0x8E1A1E)), (1, RGBA(0x5A0C12))])
    centerLight(c, RGBA(0xC9433A), 0.55)
    // Seigaiha wave pattern, very faint.
    layer(c, alpha: 0.09, mask: calmStrong) { l in
        let r: CGFloat = 70
        l.setStrokeColor(RGBA(0xF5C86A).cg)
        l.setLineWidth(2)
        var row = 0
        var y: CGFloat = -r
        while y < HF + r {
            var x: CGFloat = row % 2 == 0 ? 0 : r
            while x < WF + r {
                for k in 1...3 { l.addEllipse(in: CGRect(x: x - r * CGFloat(k) / 3, y: y - r * CGFloat(k) / 3,
                                                         width: 2 * r * CGFloat(k) / 3, height: 2 * r * CGFloat(k) / 3)) }
                l.strokePath()
                x += 2 * r
            }
            y += r * 0.5
            row += 1
        }
    }
    let golds = [RGBA(0xF5C86A), RGBA(0xFFDE9A), RGBA(0xFF9A4A)]
    layer(c, blur: 18, mask: calmMedium) { l in
        bokehField(l, rng, count: 50, rMin: 30, rMax: 90, colors: golds, aMin: 0.12, aMax: 0.3)
    }
    layer(c, blur: 10, mask: calmMedium) { l in
        let far: [(CGFloat, CGFloat, CGFloat)] = [(0.28, 0.1, 60), (0.38, 0.05, 48), (0.62, 0.06, 52), (0.72, 0.11, 64),
                                                  (0.03, 0.58, 70), (0.97, 0.6, 70), (0.5, 0.03, 40)]
        for f in far { lantern(l, P(WF * f.0, HF * f.1), f.2, glow: 0.4) }
    }
    layer(c, mask: calmStrong) { l in
        let pinks = [RGBA(0xF7C4CF), RGBA(0xFBE2E6), RGBA(0xF29BB0)]
        blossomBranch(l, rng, from: P(-20, HF * 0.02), angle: 0.25, length: 300, width: 22, flower: 22, colors: pinks)
        blossomBranch(l, rng, from: P(WF + 20, HF * 0.04), angle: CGFloat.pi - 0.3, length: 290, width: 22,
                      flower: 22, colors: pinks)
    }
    layer(c, mask: calmStrong) { l in
        let near: [(CGFloat, CGFloat, CGFloat)] = [(0.07, 0.3, 140), (0.19, 0.16, 105), (0.81, 0.17, 110),
                                                   (0.93, 0.32, 150)]
        for n in near { lantern(l, P(WF * n.0, HF * n.1), n.2) }
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        glitter(l, rng, count: 140, colors: golds, rMin: 1.5, rMax: 4, avoid: 1, topBias: 0.3)
        for _ in 0..<10 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(12, 26), RGBA(0xFFE3A0)) }
    }
    finish(c, vignetteStrength: 0.55, vignetteColor: RGBA(0x1A0204))
}

func drawValentine(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0xC84C6E)), (0.5, RGBA(0xE58AA0)), (1, RGBA(0xB8466A))])
    centerLight(c, RGBA(0xF6C4CF), 0.6)
    let reds = [RGBA(0xD6284E), RGBA(0xF25C7A), RGBA(0xFFC2CF), RGBA(0xB5173D), RGBA(0xFF8FA8)]
    layer(c, blur: 20, mask: calmMedium) { l in
        for _ in 0..<26 {
            heart(l, edgePoint(rng, avoid: 0.85, margin: 60), rng.range(120, 260), rng.pick(reds).alpha(0.4),
                  rot: rng.range(-0.4, 0.4), shine: false)
        }
    }
    layer(c, blur: 8, mask: calmMedium) { l in
        bokehField(l, rng, count: 50, rMin: 20, rMax: 60, colors: [white, RGBA(0xFFD6E0)], aMin: 0.12, aMax: 0.3)
    }
    layer(c, blur: 3, mask: calmStrong) { l in
        for _ in 0..<20 {
            heart(l, edgePoint(rng, avoid: 1, margin: 40), rng.range(50, 90), rng.pick(reds), rot: rng.range(-0.4, 0.4))
        }
    }
    layer(c, mask: calmStrong) { l in
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.12, 190), (0.2, 0.05, 110), (0.04, 0.4, 130),
                                                    (0.15, 0.3, 80), (0.92, 0.1, 200), (0.8, 0.05, 100),
                                                    (0.96, 0.38, 140), (0.85, 0.28, 85), (0.06, 0.82, 150),
                                                    (0.94, 0.8, 160), (0.36, 0.04, 70), (0.64, 0.05, 75)]
        for s in spots {
            heart(l, P(WF * s.0, HF * s.1), s.2, rng.pick(Array(reds.prefix(4))), rot: rng.range(-0.35, 0.35))
        }
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<14 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(10, 22), white) }
        glitter(l, rng, count: 80, colors: [white], rMin: 1.5, rMax: 3.5)
    }
    finish(c, vignetteStrength: 0.4, vignetteColor: RGBA(0x5A0A22))
}

func drawStPatricks(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x0A3220)), (0.55, RGBA(0x1C6A3E)), (1, RGBA(0x0B3521))])
    centerLight(c, RGBA(0x6DB878), 0.5)
    layer(c, blur: 30, alpha: 0.6, blend: .screen) { l in
        lightBeams(l, origin: P(WF * 0.5, -HF * 0.25), angles: [1.05, 1.25, 1.45, 1.7, 1.9, 2.1],
                   spread: 0.035, length: HF * 1.3, RGBA(0xE9F7C8), 0.22)
    }
    let greens = [RGBA(0x3DAA5A), RGBA(0x2B8C45), RGBA(0x5CC46E), RGBA(0x1F7A3A)]
    layer(c, blur: 16, mask: calmMedium) { l in
        for _ in 0..<30 {
            shamrock(l, edgePoint(rng, avoid: 0.9, margin: 60), rng.range(70, 140), rng.pick(greens).lighter(0.2).alpha(0.6),
                     rot: rng.range(0, twoPi))
        }
    }
    layer(c, blur: 8, mask: calmMedium) { l in
        bokehField(l, rng, count: 50, rMin: 16, rMax: 50, colors: [RGBA(0xF3D27A), RGBA(0xFFF0B8)], aMin: 0.15, aMax: 0.35)
    }
    layer(c, mask: calmStrong) { l in
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.07, 0.12, 150), (0.2, 0.05, 90), (0.04, 0.42, 110),
                                                    (0.14, 0.28, 70), (0.93, 0.11, 160), (0.8, 0.06, 95),
                                                    (0.96, 0.4, 115), (0.86, 0.26, 75), (0.05, 0.84, 130),
                                                    (0.95, 0.82, 140), (0.37, 0.05, 60), (0.63, 0.04, 65)]
        for s in spots {
            shamrock(l, P(WF * s.0, HF * s.1), s.2, rng.pick(greens), rot: rng.range(0, twoPi))
        }
    }
    layer(c, mask: calmStrong, glow: 6) { l in
        glitter(l, rng, count: 110, colors: [RGBA(0xF3D27A), RGBA(0xFFF0B8)], rMin: 1.5, rMax: 4, topBias: 0.3)
        for _ in 0..<12 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(12, 26), RGBA(0xFFE9A8)) }
    }
    finish(c, vignetteStrength: 0.55, vignetteColor: RGBA(0x021208))
}

func easterEgg(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, rot: CGFloat, rng: RNG) {
    let pal = [RGBA(0xF7B6C8), RGBA(0xB9E3C6), RGBA(0xBFD7F5), RGBA(0xFFE3A3), RGBA(0xD8C4F0), RGBA(0xFFC9A8)]
    let baseC = rng.pick(pal)
    var accent = rng.pick(pal)
    while accent.r == baseC.r && accent.g == baseC.g { accent = rng.pick(pal) }
    let path = place(eggPath, p, s, rot: rot, sx: 0.95)
    glowSpot(c, P(p.x + s * 0.1, p.y + s * 0.9), s * 0.9, RGBA(0x3A6A2A), 0.35, sy: 0.3)
    fill(c, path, baseC)
    c.saveGState()
    c.addPath(path)
    c.clip()
    c.translateBy(x: p.x, y: p.y)
    c.rotate(by: rot)
    let bands: [CGFloat] = [-0.45, 0.0, 0.45]
    for (i, by) in bands.enumerated() {
        let style = (i + rng.int(3)) % 3
        let col = i == 1 ? accent : accent.lighter(0.35)
        if style == 0 {
            let z = CGMutablePath()
            for k in 0...16 {
                let x = -s + CGFloat(k) * s / 8
                let y = by * s + (k % 2 == 0 ? -s * 0.06 : s * 0.06)
                if k == 0 { z.move(to: P(x, y)) } else { z.addLine(to: P(x, y)) }
            }
            stroke(c, z, col, s * 0.07)
        } else if style == 1 {
            for k in 0..<9 { fill(c, circle(P(-s * 0.8 + CGFloat(k) * s * 0.2, by * s), s * 0.055), col) }
        } else {
            fill(c, CGPath(rect: CGRect(x: -s, y: by * s - s * 0.06, width: 2 * s, height: s * 0.12), transform: nil), col)
        }
    }
    c.rotate(by: -rot)
    c.translateBy(x: -p.x, y: -p.y)
    fillRadial(c, nil, [(0, white.alpha(0.55)), (0.35, white.alpha(0)), (0.75, black.alpha(0)), (1, black.alpha(0.22))],
               center: P(p.x - s * 0.3, p.y - s * 0.4), radius: s * 1.7)
    c.restoreGState()
}

func drawEaster(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x9ECFEA)), (0.55, RGBA(0xD8ECEF)), (1, RGBA(0xEDE6CF))])
    glowSpot(c, P(WF * 0.5, HF * 0.05), WF * 0.6, RGBA(0xFFF6D8), 0.7, sy: 0.7)
    centerLight(c, RGBA(0xE9DCCB), 0.35)
    let pastel = [RGBA(0xF7B6C8), RGBA(0xB9E3C6), RGBA(0xFFE3A3), RGBA(0xD8C4F0), white]
    layer(c, blur: 22, mask: calmMedium) { l in
        bokehField(l, rng, count: 45, rMin: 40, rMax: 110, colors: pastel, aMin: 0.2, aMax: 0.45, topBias: 0.6, yMax: 0.7)
    }
    // Blossom branches reaching in from the upper side edges.
    layer(c, mask: calmStrong) { l in
        let blooms = [RGBA(0xFBE2E6), RGBA(0xF7C4CF), white]
        blossomBranch(l, rng, from: P(-20, HF * 0.2), angle: -0.15, length: 250, width: 18, flower: 20, colors: blooms)
        blossomBranch(l, rng, from: P(WF + 20, HF * 0.24), angle: CGFloat.pi + 0.15, length: 240, width: 18,
                      flower: 20, colors: blooms)
    }
    // Bunting across the top corners.
    layer(c, blur: 1, mask: calmStrong) { l in
        let runs: [(CGPoint, CGPoint)] = [(P(-20, HF * 0.03), P(WF * 0.42, HF * 0.0)),
                                          (P(WF * 0.58, HF * 0.0), P(WF + 20, HF * 0.03))]
        for (a, b) in runs {
            let pts = swag(from: a, to: b, sag: HF * 0.12, spacing: 78)
            let line = CGMutablePath()
            line.addLines(between: pts)
            stroke(l, line, RGBA(0x9A8A7A), 2.5)
            for (i, q) in pts.enumerated() where i < pts.count - 1 {
                let n = pts[i + 1]
                let mid = P((q.x + n.x) / 2, (q.y + n.y) / 2 + 70)
                let flag = CGMutablePath()
                flag.move(to: add(q, P(4, 0)))
                flag.addLine(to: add(n, P(-4, 0)))
                flag.addLine(to: mid)
                flag.closeSubpath()
                let col = pastel[i % 4]
                fillLinear(l, flag, [(0, col.lighter(0.15)), (1, col.darker(0.12))], q, mid)
            }
        }
    }
    // Rolling hills.
    layer(c, blur: 6) { l in
        let hill = CGMutablePath()
        hill.move(to: P(0, HF * 0.8))
        hill.addCurve(to: P(WF, HF * 0.78), control1: P(WF * 0.3, HF * 0.74), control2: P(WF * 0.65, HF * 0.86))
        hill.addLine(to: P(WF, HF))
        hill.addLine(to: P(0, HF))
        hill.closeSubpath()
        fillLinear(l, hill, [(0, RGBA(0xC7E3B0)), (1, RGBA(0xA9D296))], P(0, HF * 0.65), P(0, HF))
    }
    layer(c) { l in
        let hill = CGMutablePath()
        hill.move(to: P(0, HF * 0.87))
        hill.addCurve(to: P(WF, HF * 0.83), control1: P(WF * 0.35, HF * 0.9), control2: P(WF * 0.7, HF * 0.76))
        hill.addLine(to: P(WF, HF))
        hill.addLine(to: P(0, HF))
        hill.closeSubpath()
        fillLinear(l, hill, [(0, RGBA(0x9CCB84)), (1, RGBA(0x6FA85E))], P(0, HF * 0.8), P(0, HF))
    }
    // Eggs and flowers in the bottom corners.
    layer(c) { l in
        let eggs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(0.07, 0.9, 130, -0.2), (0.2, 0.93, 105, 0.15),
                                                            (0.31, 0.96, 80, -0.1), (0.12, 0.98, 95, 0.3),
                                                            (0.93, 0.9, 135, 0.2), (0.8, 0.94, 100, -0.15),
                                                            (0.69, 0.965, 78, 0.1), (0.89, 0.99, 92, -0.3)]
        for e in eggs { easterEgg(l, P(WF * e.0, HF * e.1), e.2, rot: e.3, rng: rng) }
        // grass blades in front
        for _ in 0..<520 {
            let x = rng.chance(0.5) ? rng.range(-10, WF * 0.38) : rng.range(WF * 0.62, WF + 10)
            let bh = rng.range(30, 90)
            let baseP = P(x, HF + 5)
            let tip = P(x + rng.range(-25, 25), HF + 5 - bh - (abs(x - WF / 2) > WF * 0.4 ? 30 : 0))
            let blade = CGMutablePath()
            blade.move(to: P(baseP.x - 5, baseP.y))
            blade.addQuadCurve(to: tip, control: P(baseP.x - 2, baseP.y - bh * 0.6))
            blade.addQuadCurve(to: P(baseP.x + 5, baseP.y), control: P(baseP.x + 3, baseP.y - bh * 0.6))
            blade.closeSubpath()
            fill(l, blade, RGBA(0x6FA85E).mix(RGBA(0xA8D88A), rng.unit()))
        }
        let flowerCols = [white, RGBA(0xFFE3A3), RGBA(0xF7B6C8), RGBA(0xD8C4F0)]
        for _ in 0..<26 {
            let x = rng.chance(0.5) ? rng.range(10, WF * 0.27) : rng.range(WF * 0.73, WF - 10)
            let p = P(x, HF * rng.range(0.84, 0.99))
            blossom(l, p, rng.range(10, 18), rng.pick(flowerCols), rot: rng.range(0, twoPi))
        }
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<10 { sparkle(l, edgePoint(rng, topBias: 0.6, yMax: 0.7), rng.range(10, 20), white) }
    }
    finish(c, vignetteStrength: 0.22, vignetteColor: RGBA(0x4A5A3A))
}

func flagBanner(_ c: CGContext, rng: RNG) {
    let red = RGBA(0xC4142E), cream = RGBA(0xF4F1EA), navy = RGBA(0x16255A)
    let origin = P(-40, HF * 0.72)
    let ang: CGFloat = 0.42
    let u = dir(ang), v = dir(ang + CGFloat.pi / 2)
    let L = WF * 0.36, sw: CGFloat = 36
    let k = twoPi / (L * 0.55)
    func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
        let wave = 26 * sin(a * k + 0.6) * (a / L + 0.2)
        return add(add(origin, u, a), v, b + wave)
    }
    let samples = 60
    for i in 0..<13 {
        let b0 = CGFloat(i) * sw, b1 = b0 + sw
        let path = CGMutablePath()
        for s in 0...samples { let a = L * CGFloat(s) / CGFloat(samples); s == 0 ? path.move(to: pt(a, b0)) : path.addLine(to: pt(a, b0)) }
        for s in (0...samples).reversed() { path.addLine(to: pt(L * CGFloat(s) / CGFloat(samples), b1)) }
        path.closeSubpath()
        fill(c, path, i % 2 == 0 ? red : cream)
    }
    let cantonL = L * 0.4, cantonH = sw * 7
    let canton = CGMutablePath()
    for s in 0...30 { let a = cantonL * CGFloat(s) / 30; s == 0 ? canton.move(to: pt(a, 0)) : canton.addLine(to: pt(a, 0)) }
    for s in (0...30).reversed() { canton.addLine(to: pt(cantonL * CGFloat(s) / 30, cantonH)) }
    canton.closeSubpath()
    fill(c, canton, navy)
    for row in 0..<5 {
        for col in 0..<6 {
            let a = cantonL * (CGFloat(col) + 0.5 + (row % 2 == 0 ? 0 : 0.5)) / 6.5
            let b = cantonH * (CGFloat(row) + 0.6) / 5.4
            fill(c, place(star5, pt(a, b), 10, rot: ang), cream)
        }
    }
    // Fabric shading.
    for s in 0..<samples {
        let a0 = L * CGFloat(s) / CGFloat(samples), a1 = L * CGFloat(s + 1) / CGFloat(samples)
        let shade = 0.5 + 0.5 * cos(a0 * k + 0.6)
        let q = CGMutablePath()
        q.move(to: pt(a0, -2)); q.addLine(to: pt(a1, -2)); q.addLine(to: pt(a1, sw * 13 + 2)); q.addLine(to: pt(a0, sw * 13 + 2))
        q.closeSubpath()
        fill(c, q, shade > 0.5 ? white.alpha((shade - 0.5) * 0.25) : black.alpha((0.5 - shade) * 0.5))
    }
}

func drawFourthOfJuly(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x050C26)), (0.5, RGBA(0x122450)), (1, RGBA(0x0C1636))])
    centerLight(c, RGBA(0x40619A), 0.5)
    layer(c, blur: 20, mask: calmMedium) { l in
        bokehField(l, rng, count: 55, rMin: 30, rMax: 90, colors: [RGBA(0xFF5A6A), white, RGBA(0x6AAFFF)],
                   aMin: 0.1, aMax: 0.26, topBias: 0.4)
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<160 {
            let p = edgePoint(rng, avoid: 1, topBias: 0.8, yMax: 0.6)
            fill(l, circle(p, rng.range(0.8, 2.4)), white.alpha(rng.range(0.4, 0.9)))
        }
    }
    layer(c, blur: 2, blend: .screen, mask: calmMedium, glow: 18, glowAlpha: 1.0) { l in
        let red = RGBA(0xFF3B4E), blue = RGBA(0x4C9BFF)
        let bursts: [(CGFloat, CGFloat, CGFloat, RGBA, RGBA)] = [
            (0.13, 0.18, 280, red, RGBA(0xFFD0D6)), (0.86, 0.16, 310, blue, RGBA(0xDDEBFF)),
            (0.5, 0.07, 170, white, RGBA(0xFFFFFF)), (0.32, 0.07, 140, blue, white), (0.69, 0.09, 150, red, white),
            (0.05, 0.5, 150, white, RGBA(0xDDEBFF)), (0.96, 0.48, 160, red, RGBA(0xFFD0D6))]
        for b in bursts { firework(l, P(WF * b.0, HF * b.1), b.2, b.3, b.4, rng) }
    }
    layer(c, blur: 2.5) { l in
        flagBanner(l, rng: rng)
        l.saveGState()
        l.translateBy(x: WF, y: 0)
        l.scaleBy(x: -1, y: 1)
        flagBanner(l, rng: rng)
        l.restoreGState()
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        for _ in 0..<16 {
            let p = edgePoint(rng, topBias: 0.5, yMax: 0.75)
            fill(l, place(star5, p, rng.range(10, 22), rot: rng.range(-0.3, 0.3)), white.alpha(0.9))
        }
    }
    finish(c, vignetteStrength: 0.55)
}

func drawHalloween(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x120A24)), (0.45, RGBA(0x2E1C4A)), (0.78, RGBA(0x5C3050)), (1, RGBA(0xB85A34))])
    centerLight(c, RGBA(0x6E4A78), 0.5)
    let moonP = P(WF * 0.8, HF * 0.19)
    glowSpot(c, moonP, 620, RGBA(0xF6E3B0), 0.4)
    glowSpot(c, moonP, 260, RGBA(0xFFF2D0), 0.5)
    layer(c, mask: calmStrong) { l in
        for _ in 0..<110 {
            let p = edgePoint(rng, topBias: 0.9, yMax: 0.5)
            fill(l, circle(p, rng.range(0.8, 2)), white.alpha(rng.range(0.3, 0.8)))
        }
        fillRadial(l, circle(moonP, 140), [(0, RGBA(0xFFF8E6)), (0.7, RGBA(0xF7E6B6)), (1, RGBA(0xE8CF94))],
                   center: P(moonP.x - 30, moonP.y - 30), radius: 170)
        for _ in 0..<9 {
            let q = add(moonP, dir(rng.range(0, twoPi)), rng.range(0, 100))
            fill(l, circle(q, rng.range(8, 26)), RGBA(0xD8C290, 0.12))
        }
    }
    layer(c, blur: 7, alpha: 0.85, mask: calmMedium) { l in
        for (x, ang) in [(WF * 0.12, -CGFloat.pi / 2 + 0.25), (WF * 0.9, -CGFloat.pi / 2 - 0.25)] {
            var segs: [Seg] = []
            growBranch(rng, from: P(x, HF + 20), angle: ang, len: 320, width: 34, depth: 0, maxDepth: 6, spread: 0.5,
                       decay: 0.72, upPull: 0.1, into: &segs)
            drawSegs(l, segs, RGBA(0x3A2450))
        }
    }
    layer(c, blur: 3, mask: calmStrong) { l in
        for _ in 0..<10 {
            let p = add(moonP, dir(rng.range(0, twoPi)), rng.range(160, 420))
            fill(l, place(batPath, p, rng.range(22, 40), rot: rng.range(-0.3, 0.3)), RGBA(0x1A0E26, 0.85))
        }
    }
    layer(c, mask: calmStrong) { l in
        for (x, ang, flip) in [(CGFloat(-30), -CGFloat.pi / 2 + 0.32, CGFloat(1)), (WF + 30, -CGFloat.pi / 2 - 0.32, -1)] {
            var segs: [Seg] = []
            growBranch(rng, from: P(x, HF + 40), angle: ang, len: 470, width: 70, depth: 0, maxDepth: 7, spread: 0.55,
                       decay: 0.7, upPull: 0.05, into: &segs)
            _ = flip
            drawSegs(l, segs, RGBA(0x0B0612))
        }
        let bats: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(0.66, 0.12, 70, -0.15), (0.72, 0.31, 55, 0.2),
                                                            (0.92, 0.32, 48, -0.1), (0.26, 0.1, 60, 0.15),
                                                            (0.4, 0.05, 38, -0.2), (0.12, 0.3, 44, 0.1)]
        for b in bats { fill(l, place(batPath, P(WF * b.0, HF * b.1), b.2, rot: b.3), RGBA(0x0B0612)) }
    }
    layer(c, blur: 28, alpha: 0.5) { l in
        for _ in 0..<18 {
            let p = P(rng.range(-100, WF + 100), HF * rng.range(0.86, 1.02))
            fill(l, ellipse(p, rng.range(200, 420), rng.range(40, 80)), RGBA(0xC9B6E0, 0.45))
        }
    }
    layer(c) { l in
        pumpkin(l, P(WF * 0.07, HF * 0.92), 130, face: true)
        pumpkin(l, P(WF * 0.17, HF * 0.97), 85, face: false)
        pumpkin(l, P(WF * 0.92, HF * 0.93), 140, face: true)
        pumpkin(l, P(WF * 0.81, HF * 0.98), 80, face: false)
    }
    finish(c, vignetteStrength: 0.6, vignetteColor: RGBA(0x05020A))
}

func drawDiwali(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x220734)), (0.5, RGBA(0x51134A)), (1, RGBA(0x2E0826))])
    centerLight(c, RGBA(0xB45A4A), 0.5)
    let warm = [RGBA(0xFFB347), RGBA(0xFFD77A), RGBA(0xFF7A59), RGBA(0xF25CA2)]
    layer(c, blur: 22, mask: calmMedium) { l in
        bokehField(l, rng, count: 60, rMin: 30, rMax: 100, colors: warm, aMin: 0.12, aMax: 0.3)
    }
    // String lights.
    layer(c, mask: calmMedium, glow: 10, glowAlpha: 1.0) { l in
        let runs: [(CGPoint, CGPoint, CGFloat)] = [(P(-20, HF * 0.02), P(WF * 0.5, HF * 0.02), HF * 0.1),
                                                   (P(WF * 0.5, HF * 0.02), P(WF + 20, HF * 0.02), HF * 0.1),
                                                   (P(-20, HF * 0.2), P(WF * 0.3, -10), HF * 0.08),
                                                   (P(WF * 0.7, -10), P(WF + 20, HF * 0.2), HF * 0.08)]
        for (a, b, sag) in runs {
            let pts = swag(from: a, to: b, sag: sag, spacing: 52)
            let wire = CGMutablePath()
            wire.addLines(between: pts)
            stroke(l, wire, RGBA(0x1A0A10, 0.8), 2)
            for q in pts {
                glowSpot(l, q, 26, RGBA(0xFFC070), 0.6)
                fill(l, circle(q, 4.5), RGBA(0xFFF0C0))
            }
        }
    }
    // Marigold garland swags and corner strands.
    layer(c, mask: calmStrong) { l in
        let oranges = [RGBA(0xF57C1F), RGBA(0xFFB31A)]
        let pts = swag(from: P(-30, -10), to: P(WF + 30, -10), sag: HF * 0.11, spacing: 30)
        for (i, q) in pts.enumerated() where personDistance(q) > 0.9 || q.y < HF * 0.13 {
            marigold(l, q, 22, oranges[(i / 3) % 2], rot: CGFloat(i))
        }
        for x in [WF * 0.035, WF * 0.1, WF * 0.9, WF * 0.965] {
            let len = HF * (x < WF / 2 ? (x < WF * 0.05 ? 0.48 : 0.34) : (x > WF * 0.95 ? 0.48 : 0.34))
            var y: CGFloat = -10
            var i = 0
            while y < len {
                marigold(l, P(x + sin(y * 0.02) * 3, y), 21, oranges[(i / 2) % 2], rot: CGFloat(i))
                y += 30
                i += 1
            }
            fill(l, circle(P(x, y + 6), 10), RGBA(0xC8102E))
            for k in 0..<7 {
                let tassel = CGMutablePath()
                tassel.move(to: P(x, y + 10))
                tassel.addLine(to: P(x + CGFloat(k - 3) * 5, y + 60))
                stroke(l, tassel, RGBA(0xF3C24A), 3)
            }
        }
    }
    layer(c) { l in
        rangoli(l, P(WF * 0.04, HF * 1.0), 400, squash: 0.45, rng: rng)
        rangoli(l, P(WF * 0.96, HF * 1.0), 400, squash: 0.45, rng: rng)
    }
    layer(c, glow: 8, glowAlpha: 0.7) { l in
        let diyas: [(CGFloat, CGFloat, CGFloat)] = [(0.06, 0.83, 62), (0.2, 0.9, 70), (0.08, 0.95, 58),
                                                    (0.94, 0.83, 62), (0.8, 0.9, 70), (0.92, 0.95, 58)]
        for d in diyas { diya(l, P(WF * d.0, HF * d.1), d.2, rng: rng) }
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        glitter(l, rng, count: 120, colors: [RGBA(0xFFE3A0), RGBA(0xFFC070)], rMin: 1.5, rMax: 3.5, topBias: 0.3)
        for _ in 0..<10 { sparkle(l, edgePoint(rng, topBias: 0.5), rng.range(10, 22), RGBA(0xFFE3A0)) }
    }
    finish(c, vignetteStrength: 0.55, vignetteColor: RGBA(0x0A0210))
}

func autumnLeaf(_ c: CGContext, _ p: CGPoint, _ s: CGFloat, _ color: RGBA, rot: CGFloat, kind: Int) {
    switch kind {
    case 0:
        let path = place(maplePath, p, s, rot: rot)
        fillLinear(c, path, [(0, color.lighter(0.18)), (1, color.darker(0.28))],
                   add(p, dir(rot - 2.2), s), add(p, dir(rot + 0.9), s))
        let veins = CGMutablePath()
        for (pos, len) in mapleLobes {
            veins.move(to: P(0, 0.1))
            veins.addLine(to: P(cos(pos - CGFloat.pi / 2) * len * 0.85, sin(pos - CGFloat.pi / 2) * len * 0.85))
        }
        veins.move(to: P(0, 0.1)); veins.addLine(to: P(0, 0.55))
        stroke(c, place(veins, p, s, rot: rot), color.darker(0.35).alpha(0.55), max(1, s * 0.025))
    case 1:
        let path = place(oakPath, p, s, rot: rot)
        fillLinear(c, path, [(0, color.lighter(0.15)), (1, color.darker(0.3))],
                   add(p, dir(rot - CGFloat.pi / 2), s), add(p, dir(rot + CGFloat.pi / 2), s))
        let v = CGMutablePath(); v.move(to: P(0, -0.9)); v.addLine(to: P(0, 1.15))
        stroke(c, place(v, p, s, rot: rot), color.darker(0.4).alpha(0.6), max(1, s * 0.03))
    default:
        leaf(c, p, s, color, rot: rot, slim: 0.62)
    }
}

func drawThanksgiving(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x4A200E)), (0.5, RGBA(0x93501F)), (1, RGBA(0x5A2810))])
    centerLight(c, RGBA(0xE3A862), 0.5)
    glowSpot(c, P(0, 0), WF * 0.45, RGBA(0xFF9A3A), 0.35)
    glowSpot(c, P(WF, 0), WF * 0.45, RGBA(0xFFB04A), 0.3)
    let cols = [RGBA(0xC2401E), RGBA(0xE0702A), RGBA(0xF0A830), RGBA(0x9A2E16), RGBA(0xB8862B), RGBA(0xD8582A)]
    layer(c, blur: 16, mask: calmMedium) { l in
        for _ in 0..<40 {
            autumnLeaf(l, edgePoint(rng, avoid: 0.9, margin: 60), rng.range(60, 120), rng.pick(cols).alpha(0.75),
                       rot: rng.range(0, twoPi), kind: rng.int(3))
        }
    }
    layer(c, blur: 8, mask: calmMedium) { l in
        bokehField(l, rng, count: 50, rMin: 15, rMax: 45, colors: [RGBA(0xFFD08A), RGBA(0xFFE6B8)], aMin: 0.15, aMax: 0.35)
    }
    layer(c, blur: 2.5, mask: calmStrong) { l in
        for _ in 0..<22 {
            autumnLeaf(l, edgePoint(rng, avoid: 1, margin: 40), rng.range(40, 70), rng.pick(cols),
                       rot: rng.range(0, twoPi), kind: rng.int(3))
        }
    }
    layer(c, mask: calmStrong) { l in
        // Dense clusters in the top corners, lighter scatter down the sides.
        for corner in [P(0, 0), P(WF, 0)] {
            for _ in 0..<38 {
                let a = rng.range(0, CGFloat.pi / 2)
                let r = rng.range(0, 560) * (0.4 + 0.6 * rng.unit())
                let p = P(abs(corner.x - cos(a) * r), sin(a) * r * 0.9)
                autumnLeaf(l, p, rng.range(70, 140), rng.pick(cols), rot: rng.range(0, twoPi), kind: rng.int(3))
            }
        }
        for _ in 0..<12 {
            let p = edgePoint(rng, avoid: 1, yMin: 0.3)
            autumnLeaf(l, p, rng.range(55, 95), rng.pick(cols), rot: rng.range(0, twoPi), kind: rng.int(3))
        }
    }
    finish(c, vignetteStrength: 0.5, vignetteColor: RGBA(0x1A0802))
}

func drawHanukkah(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x08173F)), (0.5, RGBA(0x163680)), (1, RGBA(0x0B1D52))])
    centerLight(c, RGBA(0x5C86D2), 0.5)
    let silvers = [RGBA(0xE6EEF8), RGBA(0xBFD2F0), white]
    layer(c, blur: 20, mask: calmMedium) { l in
        bokehField(l, rng, count: 60, rMin: 30, rMax: 100, colors: silvers, aMin: 0.08, aMax: 0.22)
    }
    layer(c, blur: 9, mask: calmMedium) { l in
        for _ in 0..<22 {
            let p = edgePoint(rng, avoid: 0.9, margin: 40)
            stroke(l, place(hexagramPath, p, rng.range(50, 100), rot: rng.range(-0.2, 0.2)), white.alpha(0.35), 6)
        }
    }
    let metal: Stops = [(0, RGBA(0x9AA6BA)), (0.35, white), (0.6, RGBA(0xB6C4DA)), (1, RGBA(0xEEF3FA))]
    layer(c, mask: calmStrong, glow: 6, glowAlpha: 0.7) { l in
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.13, 100), (0.2, 0.05, 60), (0.04, 0.4, 70),
                                                    (0.92, 0.12, 105), (0.8, 0.05, 62), (0.96, 0.4, 72),
                                                    (0.36, 0.05, 42), (0.64, 0.06, 45), (0.15, 0.27, 45),
                                                    (0.86, 0.27, 48)]
        for s in spots {
            let p = P(WF * s.0, HF * s.1)
            let path = place(hexagramPath, p, s.2, rot: rng.range(-0.12, 0.12))
            fill(l, path, RGBA(0x9DB8E8, 0.12))
            strokeGradient(l, path, s.2 * 0.07, metal, P(p.x - s.2, p.y - s.2), P(p.x + s.2, p.y + s.2))
        }
    }
    layer(c, glow: 10, glowAlpha: 0.6) { l in
        menorah(l, base: P(WF * 0.13, HF * 0.98), width: 460)
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        glitter(l, rng, count: 120, colors: silvers, rMin: 1.2, rMax: 3.2, topBias: 0.3)
        for _ in 0..<12 { sparkle(l, edgePoint(rng, topBias: 0.5), rng.range(10, 24), white) }
    }
    finish(c, vignetteStrength: 0.55, vignetteColor: RGBA(0x020818))
}

func drawChristmas(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x061230)), (0.45, RGBA(0x18305E)), (0.78, RGBA(0x3B5888)), (1, RGBA(0x8FA6C8))])
    centerLight(c, RGBA(0x6A88BC), 0.5, cy: 0.55)
    glowSpot(c, P(WF * 0.5, -HF * 0.1), WF * 0.5, RGBA(0xBFD4F5), 0.25)
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<180 {
            let p = edgePoint(rng, avoid: 0.9, topBias: 0.9, yMax: 0.55)
            fill(l, circle(p, rng.range(0.8, 2.2)), white.alpha(rng.range(0.3, 0.9)))
        }
        for _ in 0..<6 { sparkle(l, edgePoint(rng, topBias: 0.9, yMax: 0.4), rng.range(10, 18), white) }
    }
    // Far tree line and snow banks.
    layer(c, blur: 7) { l in
        for _ in 0..<34 {
            let x = rng.range(-40, WF + 40)
            let edge = abs(x - WF / 2) / (WF / 2)
            let h = rng.range(120, 220) * (0.7 + 0.6 * edge)
            pineTree(l, base: P(x, HF * 0.8), height: h, width: h * 0.55, color: RGBA(0x30496E), snow: RGBA(0x8DA4C6),
                     tiers: 5, rng: rng)
        }
        let bank = CGMutablePath()
        bank.move(to: P(0, HF * 0.79))
        bank.addCurve(to: P(WF, HF * 0.8), control1: P(WF * 0.3, HF * 0.76), control2: P(WF * 0.7, HF * 0.83))
        bank.addLine(to: P(WF, HF)); bank.addLine(to: P(0, HF)); bank.closeSubpath()
        fillLinear(l, bank, [(0, RGBA(0xB8C8E0)), (1, RGBA(0xDCE6F4))], P(0, HF * 0.78), P(0, HF))
    }
    layer(c, blur: 3) { l in
        let mids: [(CGFloat, CGFloat)] = [(0.2, 520), (0.27, 380), (0.78, 540), (0.71, 400), (0.33, 300), (0.66, 320)]
        for m in mids {
            pineTree(l, base: P(WF * m.0, HF * 0.9), height: m.1, width: m.1 * 0.55, color: RGBA(0x1E3A4A),
                     snow: RGBA(0xCAD8EC), tiers: 6, rng: rng)
        }
        let bank = CGMutablePath()
        bank.move(to: P(0, HF * 0.87))
        bank.addCurve(to: P(WF, HF * 0.88), control1: P(WF * 0.35, HF * 0.93), control2: P(WF * 0.65, HF * 0.84))
        bank.addLine(to: P(WF, HF)); bank.addLine(to: P(0, HF)); bank.closeSubpath()
        fillLinear(l, bank, [(0, RGBA(0xDCE7F5)), (1, RGBA(0xF4F8FD))], P(0, HF * 0.85), P(0, HF))
    }
    layer(c) { l in
        let nears: [(CGFloat, CGFloat, CGFloat)] = [(0.04, 1.0, 1700), (0.17, 1.0, 1150), (0.96, 1.0, 1750),
                                                    (0.83, 1.0, 1180)]
        for n in nears {
            pineTree(l, base: P(WF * n.0, HF * n.1 + 40), height: n.2, width: n.2 * 0.5, color: RGBA(0x123828),
                     snow: RGBA(0xF2F6FC), tiers: 8, rng: rng)
        }
    }
    // Warm fairy lights on the near trees.
    layer(c, glow: 8, glowAlpha: 1.0) { l in
        for _ in 0..<70 {
            let tree = rng.chance(0.5) ? (WF * 0.04, CGFloat(1700)) : (WF * 0.96, CGFloat(1750))
            let y = rng.range(HF + 40 - tree.1 * 0.85, HF - 40)
            let halfW = tree.1 * 0.25 * (y - (HF + 40 - tree.1)) / tree.1
            let p = P(tree.0 + rng.range(-0.8, 0.8) * halfW, y)
            glowSpot(l, p, 18, RGBA(0xFFC870), 0.7)
            fill(l, circle(p, 3), RGBA(0xFFF2C8))
        }
    }
    layer(c, blur: 2, mask: calmSoft) { l in
        for _ in 0..<260 {
            let p = edgePoint(rng, avoid: 0.6)
            fill(l, circle(p, rng.range(1.5, 4)), white.alpha(rng.range(0.5, 0.9)))
        }
    }
    layer(c, blur: 7, mask: calmStrong) { l in
        for _ in 0..<40 {
            let p = edgePoint(rng, avoid: 1)
            fill(l, circle(p, rng.range(7, 14)), white.alpha(rng.range(0.4, 0.75)))
        }
    }
    finish(c, vignetteStrength: 0.5, vignetteColor: RGBA(0x020616))
}

func drawWinter(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x4F7FB8)), (0.5, RGBA(0x9DBFE3)), (1, RGBA(0x5F8BC0))])
    centerLight(c, RGBA(0xE4EEF8), 0.45)
    layer(c, blur: 20, mask: calmMedium) { l in
        bokehField(l, rng, count: 60, rMin: 30, rMax: 100, colors: [white, RGBA(0xDDEBFA)], aMin: 0.12, aMax: 0.3)
    }
    layer(c, blur: 6, mask: calmMedium) { l in
        for i in 0..<26 {
            let p = edgePoint(rng, avoid: 0.9, margin: 40)
            snowflake(l, p, rng.range(40, 80), white.alpha(0.55), rot: rng.range(0, 1), width: 5, variant: i)
        }
    }
    layer(c, mask: calmStrong, glow: 8, glowAlpha: 0.9) { l in
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.13, 150), (0.21, 0.05, 80), (0.04, 0.42, 100),
                                                    (0.16, 0.29, 60), (0.92, 0.12, 160), (0.79, 0.05, 85),
                                                    (0.96, 0.42, 105), (0.85, 0.28, 62), (0.06, 0.82, 120),
                                                    (0.94, 0.8, 125), (0.36, 0.04, 50), (0.64, 0.05, 55)]
        for (i, s) in spots.enumerated() {
            let p = P(WF * s.0, HF * s.1)
            snowflake(l, add(p, P(4, 5)), s.2, RGBA(0x3A6094, 0.25), rot: CGFloat(i) * 0.4, width: s.2 * 0.07, variant: i)
            snowflake(l, p, s.2, white, rot: CGFloat(i) * 0.4, width: s.2 * 0.07, variant: i)
        }
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        glitter(l, rng, count: 160, colors: [white], rMin: 1.2, rMax: 3.4, avoid: 0.9)
        for _ in 0..<12 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(10, 22), white) }
    }
    finish(c, vignetteStrength: 0.4, vignetteColor: RGBA(0x0E2448))
}

// ---------- Birthday ----------

func drawBalloons(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0xE9A9BC)), (0.5, RGBA(0xF3C9C6)), (1, RGBA(0xC6A2D2))])
    centerLight(c, RGBA(0xF8DDD6), 0.45)
    let cols: [(RGBA, Bool)] = [(RGBA(0xFF6F61), false), (RGBA(0xE0B04A), true), (RGBA(0xF7A8B8), false),
                                (RGBA(0xA98BE0), false), (RGBA(0x4FB8B4), false), (RGBA(0xFFFFFF), false),
                                (RGBA(0xF2C14E), false)]
    layer(c, blur: 16, mask: calmMedium) { l in
        for _ in 0..<16 {
            let p = edgePoint(rng, avoid: 0.95, topBias: 0.4, margin: 60)
            let col = rng.pick(cols)
            balloon(l, p, rng.range(70, 110), col.0.alpha(0.7), metallic: col.1, rot: rng.range(-0.2, 0.2),
                    stringTo: nil, rng: rng)
        }
    }
    layer(c, blur: 4, mask: calmStrong) { l in
        for _ in 0..<70 {
            confettiPiece(l, edgePoint(rng, topBias: 0.3), rng.range(6, 12), rng.pick(cols).0, rng: rng)
        }
    }
    layer(c, mask: calmStrong) { l in
        let clusters: [(CGFloat, CGFloat, CGFloat)] = [(0.11, 0.2, 1), (0.89, 0.2, -1)]
        for cl in clusters {
            let anchor = P(WF * (cl.2 > 0 ? 0.03 : 0.97), HF * 1.05)
            let offsets: [(CGFloat, CGFloat, CGFloat)] = [(-120, -80, 150), (60, -140, 140), (170, 10, 130),
                                                          (-20, 40, 165), (-170, 120, 140), (110, 170, 125),
                                                          (230, -170, 110), (-60, 260, 120)]
            for (i, o) in offsets.enumerated() {
                let p = P(WF * cl.0 + o.0 * cl.2, HF * cl.1 + o.1)
                let col = cols[(i + (cl.2 > 0 ? 0 : 3)) % cols.count]
                balloon(l, p, o.2, col.0, metallic: col.1, rot: rng.range(-0.18, 0.18) + (cl.2 > 0 ? -0.08 : 0.08),
                        stringTo: anchor, rng: rng)
            }
        }
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<40 {
            confettiPiece(l, edgePoint(rng, topBias: 0.2), rng.range(8, 15), rng.pick(cols).0, rng: rng)
        }
        for _ in 0..<10 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(10, 20), white) }
    }
    finish(c, vignetteStrength: 0.3, vignetteColor: RGBA(0x5A2A50))
}

func drawConfettiParty(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x2A0E4A)), (0.5, RGBA(0x5E2385)), (1, RGBA(0x2E0F4C))])
    centerLight(c, RGBA(0x9C5BB8), 0.55)
    let cols = [RGBA(0xFF4F8B), RGBA(0xFFC93C), RGBA(0x3DD6D0), RGBA(0x7CF29A), RGBA(0xFF8A3D), RGBA(0x8C7CFF), white]
    layer(c, blur: 22, mask: calmMedium) { l in
        bokehField(l, rng, count: 60, rMin: 30, rMax: 100, colors: cols, aMin: 0.1, aMax: 0.25)
    }
    layer(c, blur: 7, mask: calmMedium) { l in
        for _ in 0..<160 {
            confettiPiece(l, edgePoint(rng, avoid: 0.95, topBias: 0.5), rng.range(6, 11), rng.pick(cols), rng: rng)
        }
    }
    layer(c, blur: 2, mask: calmStrong) { l in
        for _ in 0..<140 {
            confettiPiece(l, edgePoint(rng, topBias: 0.45), rng.range(9, 15), rng.pick(cols), rng: rng)
        }
    }
    layer(c, mask: calmStrong) { l in
        let runs: [(CGPoint, CGPoint, CGFloat, CGFloat)] = [
            (P(-40, HF * 0.05), P(WF * 0.3, HF * 0.08), 5, 40), (P(-40, HF * 0.2), P(WF * 0.12, HF * 0.75), 6, 36),
            (P(WF * 0.06, -30), P(WF * 0.42, HF * 0.02), 4, 30), (P(WF + 40, HF * 0.06), P(WF * 0.7, HF * 0.1), 5, 40),
            (P(WF + 40, HF * 0.22), P(WF * 0.88, HF * 0.78), 6, 36), (P(WF * 0.94, -30), P(WF * 0.58, HF * 0.02), 4, 30)]
        for (i, r) in runs.enumerated() {
            streamer(l, from: r.0, to: r.1, curls: r.2, amp: r.3, width: 11, cols[i % 6])
        }
        for _ in 0..<60 {
            confettiPiece(l, edgePoint(rng, topBias: 0.3), rng.range(12, 20), rng.pick(cols), rng: rng)
        }
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        for _ in 0..<14 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(12, 24), RGBA(0xFFF2B0)) }
    }
    finish(c, vignetteStrength: 0.5, vignetteColor: RGBA(0x0E0420))
}

func drawRainbow(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x6EBFEA)), (0.6, RGBA(0xB5E0F5)), (1, RGBA(0xDDF1FA))])
    centerLight(c, white, 0.35)
    layer(c, blur: 18, mask: calmMedium) { l in
        bokehField(l, rng, count: 40, rMin: 30, rMax: 90, colors: [white, RGBA(0xFFF3B0)], aMin: 0.2, aMax: 0.4)
    }
    layer(c, blur: 2, glow: 14, glowAlpha: 0.5) { l in
        let center = P(WF * 0.5, HF * 0.475)
        let bands = [RGBA(0xFF6B6B), RGBA(0xFFA94D), RGBA(0xFFD43B), RGBA(0x69DB7C), RGBA(0x4DABF7), RGBA(0x9775FA)]
        let outer: CGFloat = 850
        let bw: CGFloat = 46
        for (i, col) in bands.enumerated() {
            let r = outer - bw * (CGFloat(i) + 0.5)
            let arc = CGMutablePath()
            arc.addArc(center: center, radius: r, startAngle: CGFloat.pi, endAngle: 0, clockwise: false)
            stroke(l, arc, col, bw + 1)
        }
    }
    layer(c, blur: 10, mask: calmMedium) { l in
        for _ in 0..<6 {
            let p = edgePoint(rng, avoid: 1, topBias: 0.6, yMax: 0.5)
            cloud(l, p, rng.range(160, 260), rng: rng, shade: RGBA(0xD8ECF8))
        }
    }
    layer(c) { l in
        cloud(l, P(WF * 0.1, HF * 0.5), 500, rng: rng, shade: RGBA(0xC9E2F4))
        cloud(l, P(WF * 0.9, HF * 0.5), 510, rng: rng, shade: RGBA(0xC9E2F4))
        cloud(l, P(WF * 0.06, HF * 1.0), 560, rng: rng, shade: RGBA(0xC9E2F4))
        cloud(l, P(WF * 0.94, HF * 1.0), 580, rng: rng, shade: RGBA(0xC9E2F4))
    }
    let starCols = [RGBA(0xFFD43B), RGBA(0xFF8FB1), RGBA(0x8CE99A), RGBA(0xB197FC), RGBA(0xFFA94D)]
    layer(c, mask: calmStrong) { l in
        let spots: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.07, 80), (0.22, 0.035, 46), (0.06, 0.2, 54), (0.36, 0.025, 32),
                                                    (0.92, 0.07, 84), (0.78, 0.035, 48), (0.94, 0.2, 56), (0.64, 0.025, 32),
                                                    (0.5, 0.24, 30), (0.38, 0.3, 24), (0.62, 0.3, 24),
                                                    (0.05, 0.64, 46), (0.95, 0.66, 48), (0.06, 0.8, 36), (0.94, 0.82, 38)]
        for (i, s) in spots.enumerated() {
            let p = P(WF * s.0, HF * s.1)
            let col = starCols[i % starCols.count]
            let path = place(star5, p, s.2, rot: rng.range(-0.3, 0.3))
            glowSpot(l, p, s.2 * 1.8, white, 0.4)
            l.addPath(path)
            l.setStrokeColor(col.cg)
            l.setLineWidth(s.2 * 0.22)
            l.strokePath()
            fillLinear(l, path, [(0, col.lighter(0.3)), (1, col.darker(0.08))], P(p.x, p.y - s.2), P(p.x, p.y + s.2))
            fill(l, ellipse(P(p.x - s.2 * 0.2, p.y - s.2 * 0.25), s.2 * 0.12, s.2 * 0.07, rot: -0.5), white.alpha(0.8))
        }
    }
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<16 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(10, 20), white) }
        for _ in 0..<40 {
            fill(l, circle(edgePoint(rng, topBias: 0.3), rng.range(3, 7)), rng.pick(starCols))
        }
    }
    finish(c, vignetteStrength: 0.18, vignetteColor: RGBA(0x1A4A7A))
}

// ---------- Anniversary ----------

func drawGoldBokeh(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x1A1108)), (0.5, RGBA(0x382612)), (1, RGBA(0x160E06))])
    centerLight(c, RGBA(0x9A7443), 0.6)
    glowSpot(c, P(WF * 0.9, HF * 0.05), WF * 0.4, RGBA(0xFFC66A), 0.35)
    glowSpot(c, P(WF * 0.05, HF * 0.95), WF * 0.35, RGBA(0xE0A050), 0.25)
    let golds = [RGBA(0xF3D08A), RGBA(0xE8B860), RGBA(0xFFF1C9), RGBA(0xD9A24A), RGBA(0xFFDDA0)]
    layer(c, blur: 34, mask: calmSoft) { l in
        bokehField(l, rng, count: 50, rMin: 90, rMax: 190, colors: golds, aMin: 0.1, aMax: 0.22, avoid: 0.7)
    }
    layer(c, blur: 12, blend: .screen, mask: calmMedium) { l in
        bokehField(l, rng, count: 80, rMin: 40, rMax: 95, colors: golds, aMin: 0.15, aMax: 0.35)
    }
    layer(c, blur: 3, blend: .screen, mask: calmStrong) { l in
        bokehField(l, rng, count: 90, rMin: 14, rMax: 40, colors: golds, aMin: 0.25, aMax: 0.55, avoid: 1)
    }
    layer(c, mask: calmStrong, glow: 6, glowAlpha: 1.0) { l in
        glitter(l, rng, count: 200, colors: golds, rMin: 1.2, rMax: 3.5, topBias: 0.2)
        for _ in 0..<16 { sparkle(l, edgePoint(rng, topBias: 0.3), rng.range(12, 28), RGBA(0xFFF1C9)) }
    }
    finish(c, vignetteStrength: 0.55)
}

func drawRoses(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x24040A)), (0.5, RGBA(0x560D18)), (1, RGBA(0x24040A))])
    centerLight(c, RGBA(0x93303C), 0.55)
    let reds = [RGBA(0xC81E36), RGBA(0xE04A5E), RGBA(0x9A0F24), RGBA(0xF08A9A)]
    layer(c, blur: 22, mask: calmMedium) { l in
        bokehField(l, rng, count: 55, rMin: 30, rMax: 100, colors: reds + [RGBA(0xF6C27A)], aMin: 0.1, aMax: 0.26)
    }
    layer(c, blur: 12, mask: calmMedium) { l in
        for _ in 0..<16 {
            heart(l, edgePoint(rng, avoid: 0.9, margin: 40), rng.range(80, 150), rng.pick(reds).alpha(0.4),
                  rot: rng.range(-0.3, 0.3), shine: false)
        }
    }
    layer(c, mask: calmStrong) { l in
        let greens = [RGBA(0x1E4A2A), RGBA(0x2A5E34), RGBA(0x173A22)]
        let clusters: [(CGPoint, [(CGFloat, CGFloat, CGFloat)])] = [
            (P(0, 0), [(70, 60, 190), (260, 30, 130), (40, 250, 140), (200, 190, 95)]),
            (P(WF, 0), [(-80, 70, 200), (-270, 35, 125), (-50, 260, 135), (-210, 200, 90)]),
            (P(0, HF), [(80, -60, 170), (250, -20, 115), (20, -230, 105)]),
            (P(WF, HF), [(-80, -70, 175), (-255, -25, 110), (-25, -235, 100)])]
        for (corner, roses) in clusters {
            for _ in 0..<9 {
                let r = roses[rng.int(roses.count)]
                let q = P(corner.x + r.0 + rng.range(-1, 1) * r.2 * 1.1, corner.y + r.1 + rng.range(-1, 1) * r.2 * 1.1)
                leaf(l, q, r.2 * rng.range(0.55, 0.8), rng.pick(greens), rot: rng.range(0, twoPi), slim: 0.6)
            }
            for r in roses {
                rose(l, P(corner.x + r.0, corner.y + r.1), r.2, rng.pick([reds[0], reds[2], RGBA(0xB0142C)]), rng: rng)
            }
        }
    }
    layer(c, blur: 1.5, mask: calmStrong) { l in
        for _ in 0..<26 {
            let p = edgePoint(rng, avoid: 1, topBias: 0.2)
            let s = rng.range(16, 32)
            let rot = rng.range(0, twoPi)
            let petal = place(heartPath, p, s, rot: rot, sx: 0.8)
            fillLinear(l, petal, [(0, reds[0].lighter(0.15)), (1, reds[2].darker(0.2))], add(p, dir(rot), -s), add(p, dir(rot), s))
        }
    }
    layer(c, mask: calmStrong, glow: 5) { l in
        glitter(l, rng, count: 80, colors: [RGBA(0xF6C27A), RGBA(0xFFE3B0)], rMin: 1.2, rMax: 3, topBias: 0.2)
        for _ in 0..<8 { sparkle(l, edgePoint(rng, topBias: 0.4), rng.range(10, 20), RGBA(0xFFE3B0)) }
    }
    finish(c, vignetteStrength: 0.55, vignetteColor: RGBA(0x0A0003))
}

func decoCorner(_ c: CGContext, _ metal: Stops) {
    // Drawn for the top-left corner; caller mirrors.
    let inset: CGFloat = 56
    for k in 0..<5 {
        let r = 140 + CGFloat(k) * 46
        let arc = CGMutablePath()
        arc.addArc(center: P(inset, inset), radius: r, startAngle: 0, endAngle: CGFloat.pi / 2, clockwise: false)
        strokeGradient(c, arc, k == 0 ? 3 : 1.6, metal, P(0, 0), P(r, r))
    }
    for i in 1..<4 {
        let a = CGFloat(i) / 4 * CGFloat.pi / 2
        let q = add(P(inset, inset), dir(a), 140 + 2 * 46)
        let d = place(starPath(points: 4, inner: 0.35), q, 13, rot: 0)
        fillLinear(c, d, metal, P(q.x - 13, q.y - 13), P(q.x + 13, q.y + 13))
    }
    let fanCore = CGMutablePath()
    fanCore.move(to: P(inset, inset))
    fanCore.addArc(center: P(inset, inset), radius: 110, startAngle: 0, endAngle: CGFloat.pi / 2, clockwise: false)
    fanCore.closeSubpath()
    fillLinear(c, fanCore, [(0, white.alpha(0.18)), (1, white.alpha(0.03))], P(inset, inset), P(inset + 110, inset + 110))
    strokeGradient(c, fanCore, 2, metal, P(0, 0), P(160, 160))
}

func drawSilver(_ c: CGContext, _ rng: RNG) {
    verticalBackground(c, [(0, RGBA(0x181B22)), (0.5, RGBA(0x353A46)), (1, RGBA(0x16181E))])
    centerLight(c, RGBA(0x9098A8), 0.45)
    layer(c, blur: 40, alpha: 0.7, blend: .screen) { l in
        lightBeams(l, origin: P(-WF * 0.1, -HF * 0.2), angles: [0.55, 0.72, 0.9], spread: 0.04, length: WF * 1.1,
                   RGBA(0xDCE4F0), 0.16)
    }
    let silvers = [RGBA(0xE6EBF2), RGBA(0xC4CCD8), white, RGBA(0xD8E2F0)]
    layer(c, blur: 26, mask: calmSoft) { l in
        bokehField(l, rng, count: 55, rMin: 60, rMax: 150, colors: silvers, aMin: 0.07, aMax: 0.18, avoid: 0.75)
    }
    layer(c, blur: 8, blend: .screen, mask: calmMedium) { l in
        bokehField(l, rng, count: 70, rMin: 20, rMax: 60, colors: silvers, aMin: 0.15, aMax: 0.35)
    }
    let metal: Stops = [(0, RGBA(0x8A9099)), (0.3, RGBA(0xF4F6F8)), (0.5, RGBA(0xA7AEB8)), (0.75, white), (1, RGBA(0x7C838D))]
    layer(c, glow: 4, glowAlpha: 0.6) { l in
        for (sx, sy) in [(CGFloat(1), CGFloat(1)), (-1, 1), (1, -1), (-1, -1)] {
            l.saveGState()
            l.translateBy(x: sx > 0 ? 0 : WF, y: sy > 0 ? 0 : HF)
            l.scaleBy(x: sx, y: sy)
            decoCorner(l, metal)
            l.restoreGState()
        }
        for (inset, w) in [(CGFloat(36), CGFloat(2.2)), (46, 1)] {
            let notch: CGFloat = 26
            let r = fullRect.insetBy(dx: inset, dy: inset)
            let frame = CGMutablePath()
            frame.move(to: P(r.minX + notch, r.minY))
            frame.addLine(to: P(r.maxX - notch, r.minY)); frame.addLine(to: P(r.maxX - notch, r.minY + notch))
            frame.addLine(to: P(r.maxX, r.minY + notch)); frame.addLine(to: P(r.maxX, r.maxY - notch))
            frame.addLine(to: P(r.maxX - notch, r.maxY - notch)); frame.addLine(to: P(r.maxX - notch, r.maxY))
            frame.addLine(to: P(r.minX + notch, r.maxY)); frame.addLine(to: P(r.minX + notch, r.maxY - notch))
            frame.addLine(to: P(r.minX, r.maxY - notch)); frame.addLine(to: P(r.minX, r.minY + notch))
            frame.addLine(to: P(r.minX + notch, r.minY + notch)); frame.closeSubpath()
            strokeGradient(l, frame, w, metal, P(0, 0), P(WF, HF))
        }
    }
    layer(c, mask: calmStrong, glow: 6, glowAlpha: 1.0) { l in
        glitter(l, rng, count: 180, colors: silvers, rMin: 1.2, rMax: 3.2, topBias: 0.2)
        for _ in 0..<16 { sparkle(l, edgePoint(rng, topBias: 0.3), rng.range(12, 28), white) }
    }
    finish(c, vignetteStrength: 0.5)
}

// ---------- Winter Lodge (outdoor, storybook) ----------

/// Faded storybook palette for the winter lodge scene.
enum Lodge {
    static let skyTop = RGBA(0x283063)
    static let skyMid = RGBA(0x585A92)
    static let skyRose = RGBA(0xB68AAE)
    static let horizon = RGBA(0xF4C49C)
    static let snow = RGBA(0xF4F0F3)
    static let snowShade = RGBA(0x9EA2C6)
    static let timber = RGBA(0x93603C)
    static let timberDark = RGBA(0x5A3824)
    static let glow = RGBA(0xFFC274)
    static let pine = RGBA(0x2F5550)
    static let cranberry = RGBA(0xB8494E)
    static let cream = RGBA(0xF6EAD6)
    static let stone = RGBA(0x8C8090)
}

func snowCap(_ c: CGContext, _ r: CGRect) {
    // Rounded pillow of snow sitting on top of something `r.width` wide.
    let p = CGMutablePath()
    p.move(to: P(r.minX - r.height * 0.4, r.maxY))
    p.addCurve(to: P(r.maxX + r.height * 0.4, r.maxY), control1: P(r.minX - r.height * 0.2, r.minY - r.height * 0.4),
               control2: P(r.maxX + r.height * 0.2, r.minY - r.height * 0.4))
    p.addQuadCurve(to: P(r.minX - r.height * 0.4, r.maxY), control: P(r.midX, r.maxY + r.height * 0.35))
    fillLinear(c, p, [(0, white), (1, Lodge.snowShade.lighter(0.45))], P(0, r.minY), P(0, r.maxY + r.height * 0.3))
}

func glowingWindow(_ c: CGContext, _ r: CGRect, round: Bool = false) {
    glowSpot(c, P(r.midX, r.midY), r.width * 1.6, Lodge.glow, 0.45)
    let pane = round ? CGPath(ellipseIn: r, transform: nil)
        : CGPath(roundedRect: r, cornerWidth: r.width * 0.12, cornerHeight: r.width * 0.12, transform: nil)
    fillRadial(c, pane, [(0, RGBA(0xFFF3C8)), (0.55, RGBA(0xFFCF7E)), (1, RGBA(0xE88C46))],
               center: P(r.midX, r.midY + r.height * 0.1), radius: r.width * 0.8)
    let bars = CGMutablePath()
    bars.move(to: P(r.midX, r.minY)); bars.addLine(to: P(r.midX, r.maxY))
    bars.move(to: P(r.minX, r.midY)); bars.addLine(to: P(r.maxX, r.midY))
    c.saveGState()
    c.addPath(pane)
    c.clip()
    stroke(c, bars, Lodge.timberDark, r.width * 0.07)
    c.restoreGState()
    stroke(c, pane, Lodge.cream.darker(0.1), r.width * 0.09)
    if !round { snowCap(c, CGRect(x: r.minX - 6, y: r.maxY - 2, width: r.width + 12, height: r.width * 0.16)) }
}

func lodge(_ c: CGContext, base: CGPoint, width w: CGFloat, rng: RNG) {
    let wallH = w * 0.44
    let left = base.x - w / 2, right = base.x + w / 2, top = base.y - wallH
    let apex = P(base.x, top - w * 0.42)
    let eaveL = P(base.x - w * 0.64, top + w * 0.07), eaveR = P(base.x + w * 0.64, top + w * 0.07)
    // Warm light pooling on the snow in front.
    glowSpot(c, P(base.x, base.y + w * 0.08), w * 0.9, Lodge.glow, 0.4, sy: 0.3)
    // Chimney (behind the roof snow).
    let chim = CGRect(x: base.x + w * 0.2, y: apex.y + w * 0.02, width: w * 0.12, height: w * 0.36)
    fillLinear(c, CGPath(roundedRect: chim, cornerWidth: 8, cornerHeight: 8, transform: nil),
               [(0, Lodge.stone.lighter(0.15)), (1, Lodge.stone.darker(0.3))], P(chim.minX, 0), P(chim.maxX, 0))
    for row in 0..<5 {
        let y = chim.minY + CGFloat(row) * chim.height / 5
        let line = CGMutablePath()
        line.move(to: P(chim.minX, y)); line.addLine(to: P(chim.maxX, y))
        stroke(c, line, Lodge.stone.darker(0.4).alpha(0.5), 2)
    }
    snowCap(c, CGRect(x: chim.minX - 4, y: chim.minY - w * 0.035, width: chim.width + 8, height: w * 0.05))
    // Walls: a few chunky logs, gable boards, log ends at the corners.
    let wall = CGMutablePath()
    wall.move(to: P(left, base.y)); wall.addLine(to: P(left, top)); wall.addLine(to: P(base.x, apex.y + w * 0.06))
    wall.addLine(to: P(right, top)); wall.addLine(to: P(right, base.y)); wall.closeSubpath()
    fillLinear(c, wall, [(0, Lodge.timber.lighter(0.1)), (1, Lodge.timber.darker(0.25))], P(0, apex.y), P(0, base.y))
    c.saveGState()
    c.addPath(wall)
    c.clip()
    let logs = 6
    for i in 0..<logs {
        let y0 = top + CGFloat(i) * wallH / CGFloat(logs)
        let logR = CGRect(x: left - 10, y: y0 + 2, width: w + 20, height: wallH / CGFloat(logs) - 4)
        fillLinear(c, CGPath(roundedRect: logR, cornerWidth: logR.height / 2, cornerHeight: logR.height / 2, transform: nil),
                   [(0, Lodge.timber.lighter(0.2)), (0.6, Lodge.timber), (1, Lodge.timber.darker(0.4))],
                   P(0, logR.minY), P(0, logR.maxY))
    }
    for k in 1..<7 {
        let x = left + CGFloat(k) * w / 7
        let board = CGMutablePath()
        board.move(to: P(x, apex.y)); board.addLine(to: P(x, top))
        stroke(c, board, Lodge.timberDark.alpha(0.35), 3)
    }
    c.restoreGState()
    for x in [left - w * 0.02, right + w * 0.02] {
        for i in 0..<logs {
            let center = P(x, top + (CGFloat(i) + 0.5) * wallH / CGFloat(logs))
            let rr = wallH / CGFloat(logs) * 0.55
            fillRadial(c, circle(center, rr), [(0, RGBA(0xE6BC8A)), (0.75, RGBA(0xC89262)), (1, Lodge.timberDark)],
                       center: center, radius: rr)
            stroke(c, circle(center, rr * 0.5), Lodge.timberDark.alpha(0.35), 1.5)
        }
    }
    // Windows, door, wreath, porch lantern.
    glowingWindow(c, CGRect(x: left + w * 0.08, y: top + wallH * 0.22, width: w * 0.22, height: wallH * 0.42))
    glowingWindow(c, CGRect(x: right - w * 0.3, y: top + wallH * 0.22, width: w * 0.22, height: wallH * 0.42))
    glowingWindow(c, CGRect(x: base.x - w * 0.07, y: apex.y + w * 0.17, width: w * 0.14, height: w * 0.14), round: true)
    let door = CGRect(x: base.x - w * 0.09, y: top + wallH * 0.3, width: w * 0.18, height: wallH * 0.7)
    let doorPath = CGPath(roundedRect: door, cornerWidth: w * 0.06, cornerHeight: w * 0.06, transform: nil)
    fillLinear(c, doorPath, [(0, Lodge.cranberry.darker(0.1)), (1, Lodge.cranberry.darker(0.45))],
               P(0, door.minY), P(0, door.maxY))
    fill(c, circle(P(door.maxX - w * 0.03, door.midY + w * 0.02), w * 0.01), Lodge.glow)
    let wreathC = P(door.midX, door.minY + door.height * 0.25)
    stroke(c, circle(wreathC, w * 0.036), RGBA(0x3E6A50), w * 0.022)
    fill(c, circle(add(wreathC, P(0, w * 0.034)), w * 0.012), Lodge.cranberry.lighter(0.2))
    let lanternP = P(door.maxX + w * 0.05, door.minY + door.height * 0.15)
    glowSpot(c, lanternP, w * 0.2, Lodge.glow, 0.7)
    fill(c, CGPath(roundedRect: CGRect(x: lanternP.x - w * 0.016, y: lanternP.y - w * 0.025, width: w * 0.032,
                                       height: w * 0.05), cornerWidth: 4, cornerHeight: 4, transform: nil),
         RGBA(0xFFE7A8))
    // Snow banked against the walls.
    let bank = CGMutablePath()
    bank.move(to: P(left - w * 0.12, base.y + 6))
    bank.addCurve(to: P(door.minX, base.y + 4), control1: P(left, base.y - w * 0.1), control2: P(door.minX - w * 0.12, base.y - w * 0.04))
    bank.addLine(to: P(door.maxX, base.y + 4))
    bank.addCurve(to: P(right + w * 0.12, base.y + 6), control1: P(door.maxX + w * 0.12, base.y - w * 0.05), control2: P(right, base.y - w * 0.11))
    bank.closeSubpath()
    fillLinear(c, bank, [(0, white), (1, Lodge.snowShade.lighter(0.4))], P(0, base.y - w * 0.1), P(0, base.y))
    // Roof: dark fascia under a thick, lumpy blanket of snow with icicles.
    let fascia = CGMutablePath()
    fascia.move(to: eaveL); fascia.addLine(to: apex); fascia.addLine(to: eaveR)
    stroke(c, fascia, Lodge.timberDark, w * 0.05)
    let roofSnow = CGMutablePath()
    let lift = w * 0.1
    roofSnow.move(to: add(eaveL, P(-w * 0.03, 0)))
    roofSnow.addQuadCurve(to: P(apex.x, apex.y - lift), control: P(lerp(eaveL.x, apex.x, 0.45), lerp(eaveL.y, apex.y, 0.45) - lift * 1.25))
    roofSnow.addQuadCurve(to: add(eaveR, P(w * 0.03, 0)), control: P(lerp(eaveR.x, apex.x, 0.45), lerp(eaveR.y, apex.y, 0.45) - lift * 1.25))
    let bumps = 9
    var prev = add(eaveR, P(w * 0.03, 0))
    for i in 1...bumps {
        let t = CGFloat(i) / CGFloat(bumps)
        // walk back along the underside: right eave -> apex -> left eave
        let q = t <= 0.5 ? P(lerp(eaveR.x, apex.x, t * 2), lerp(eaveR.y, apex.y, t * 2) + w * 0.012)
            : P(lerp(apex.x, eaveL.x, (t - 0.5) * 2), lerp(apex.y, eaveL.y, (t - 0.5) * 2) + w * 0.012)
        let end = i == bumps ? add(eaveL, P(-w * 0.03, 0)) : q
        let mid = P((prev.x + end.x) / 2, (prev.y + end.y) / 2 + w * rng.range(0.025, 0.045))
        roofSnow.addQuadCurve(to: end, control: mid)
        prev = end
    }
    roofSnow.closeSubpath()
    fillLinear(c, roofSnow, [(0, white), (0.7, Lodge.snow), (1, Lodge.snowShade.lighter(0.35))],
               P(0, apex.y - lift), P(0, eaveL.y + w * 0.03))
    for side in [CGFloat(-1), 1] {
        for i in 0..<7 {
            let t = (CGFloat(i) + 0.5) / 7
            let ex = side < 0 ? eaveL : eaveR
            let q = P(lerp(ex.x, apex.x, t * 0.5), lerp(ex.y, apex.y, t * 0.5) + w * 0.03)
            let len = w * rng.range(0.02, 0.055)
            let ice = CGMutablePath()
            ice.move(to: P(q.x - w * 0.009, q.y)); ice.addLine(to: P(q.x + w * 0.009, q.y))
            ice.addLine(to: P(q.x, q.y + len)); ice.closeSubpath()
            fill(c, ice, RGBA(0xE4ECF8, 0.9))
        }
    }
}

func fairyLights(_ c: CGContext, _ pts: [CGPoint], bulb: CGFloat) {
    let wire = CGMutablePath()
    wire.addLines(between: pts)
    stroke(c, wire, RGBA(0x2A2030, 0.6), 2)
    let cols = [Lodge.glow, RGBA(0xFFE3A8), RGBA(0xFF9F7A), RGBA(0xBFE3D0)]
    for (i, q) in pts.enumerated() {
        glowSpot(c, q, bulb * 5, cols[i % cols.count], 0.55)
        fill(c, circle(q, bulb), cols[i % cols.count].lighter(0.5))
    }
}

func snowman(_ c: CGContext, base p: CGPoint, _ s: CGFloat) {
    glowSpot(c, P(p.x + s * 0.2, p.y), s * 1.4, Lodge.snowShade.darker(0.3), 0.45, sy: 0.18)
    let balls: [(CGFloat, CGFloat)] = [(0, 1.0), (1.55, 0.72), (2.68, 0.52)]
    var centers: [CGPoint] = []
    for (dy, r) in balls {
        let center = P(p.x, p.y - s * (r + dy * 0.98) + s * 0.1)
        centers.append(center)
        fillRadial(c, circle(center, s * r), [(0, white), (0.6, Lodge.snow), (1, Lodge.snowShade.lighter(0.2))],
                   center: add(center, P(-s * r * 0.35, -s * r * 0.4)), radius: s * r * 1.5)
    }
    let head = centers[2], mid = centers[1]
    // Twig arms.
    for side in [CGFloat(-1), 1] {
        let arm = CGMutablePath()
        let start = add(mid, P(side * s * 0.6, -s * 0.15))
        let end = add(mid, P(side * s * 1.45, -s * 0.7))
        arm.move(to: start); arm.addLine(to: end)
        arm.move(to: add(start, P(side * s * 0.55, -s * 0.33)))
        arm.addLine(to: add(start, P(side * s * 0.75, -s * 0.2)))
        stroke(c, arm, Lodge.timberDark, s * 0.07)
    }
    // Buttons, face, carrot.
    for k in 0..<3 { fill(c, circle(add(mid, P(0, -s * 0.3 + CGFloat(k) * s * 0.27)), s * 0.06), RGBA(0x3A3038)) }
    fill(c, circle(add(head, P(-s * 0.17, -s * 0.08)), s * 0.055), RGBA(0x2A2228))
    fill(c, circle(add(head, P(s * 0.17, -s * 0.08)), s * 0.055), RGBA(0x2A2228))
    fill(c, circle(add(head, P(-s * 0.3, s * 0.1)), s * 0.07), Lodge.cranberry.alpha(0.35))
    fill(c, circle(add(head, P(s * 0.3, s * 0.1)), s * 0.07), Lodge.cranberry.alpha(0.35))
    for k in 0..<5 {
        let a = CGFloat.pi * (0.25 + 0.5 * CGFloat(k) / 4)
        fill(c, circle(add(head, add(P(0, -s * 0.02), dir(a), s * 0.24)), s * 0.03), RGBA(0x3A3038))
    }
    let nose = CGMutablePath()
    nose.move(to: add(head, P(-s * 0.02, -s * 0.03))); nose.addLine(to: add(head, P(s * 0.34, s * 0.04)))
    nose.addLine(to: add(head, P(-s * 0.02, s * 0.07))); nose.closeSubpath()
    fill(c, nose, RGBA(0xF08A3A))
    // Knitted bobble hat and scarf.
    let hat = CGMutablePath()
    hat.move(to: add(head, P(-s * 0.48, -s * 0.22)))
    hat.addCurve(to: add(head, P(s * 0.48, -s * 0.22)), control1: add(head, P(-s * 0.45, -s * 0.85)),
                 control2: add(head, P(s * 0.45, -s * 0.85)))
    hat.closeSubpath()
    fillLinear(c, hat, [(0, Lodge.cranberry.lighter(0.15)), (1, Lodge.cranberry.darker(0.2))],
               add(head, P(0, -s * 0.8)), add(head, P(0, -s * 0.2)))
    fill(c, CGPath(roundedRect: CGRect(x: head.x - s * 0.52, y: head.y - s * 0.32, width: s * 1.04, height: s * 0.16),
                   cornerWidth: s * 0.08, cornerHeight: s * 0.08, transform: nil), Lodge.cream)
    fill(c, circle(add(head, P(0, -s * 0.72)), s * 0.13), Lodge.cream)
    let scarf = CGPath(roundedRect: CGRect(x: head.x - s * 0.46, y: head.y + s * 0.38, width: s * 0.92, height: s * 0.18),
                       cornerWidth: s * 0.09, cornerHeight: s * 0.09, transform: nil)
    fill(c, scarf, RGBA(0x5E8E7A))
    let tail = CGPath(roundedRect: CGRect(x: head.x + s * 0.12, y: head.y + s * 0.45, width: s * 0.17, height: s * 0.5),
                      cornerWidth: s * 0.08, cornerHeight: s * 0.08, transform: nil)
    fill(c, tail, RGBA(0x5E8E7A).darker(0.1))
    for k in 0..<3 {
        let stripe = CGRect(x: head.x + s * 0.12, y: head.y + s * (0.6 + CGFloat(k) * 0.12), width: s * 0.17, height: s * 0.04)
        fill(c, CGPath(rect: stripe, transform: nil), Lodge.cream.alpha(0.8))
    }
}

func porchLantern(_ c: CGContext, at p: CGPoint, _ s: CGFloat) {
    glowSpot(c, P(p.x, p.y - s * 0.6), s * 4, Lodge.glow, 0.55)
    glowSpot(c, P(p.x, p.y + s * 0.1), s * 2.2, Lodge.glow, 0.35, sy: 0.25)
    let body = CGRect(x: p.x - s * 0.42, y: p.y - s * 1.15, width: s * 0.84, height: s * 1.0)
    fillRadial(c, CGPath(roundedRect: body, cornerWidth: s * 0.12, cornerHeight: s * 0.12, transform: nil),
               [(0, RGBA(0xFFF6D0)), (0.5, RGBA(0xFFD27A)), (1, RGBA(0xE89A4A))], center: P(p.x, p.y - s * 0.6),
               radius: s * 0.7)
    stroke(c, CGPath(roundedRect: body, cornerWidth: s * 0.12, cornerHeight: s * 0.12, transform: nil),
           RGBA(0x3A3036), s * 0.08)
    let bar = CGMutablePath()
    bar.move(to: P(p.x - s * 0.42, body.midY)); bar.addLine(to: P(p.x + s * 0.42, body.midY))
    bar.move(to: P(p.x, body.minY)); bar.addLine(to: P(p.x, body.maxY))
    stroke(c, bar, RGBA(0x3A3036, 0.7), s * 0.05)
    let roof = CGMutablePath()
    roof.move(to: P(p.x - s * 0.55, body.minY + 2)); roof.addLine(to: P(p.x, body.minY - s * 0.35))
    roof.addLine(to: P(p.x + s * 0.55, body.minY + 2)); roof.closeSubpath()
    fill(c, roof, RGBA(0x3A3036))
    stroke(c, circle(P(p.x, body.minY - s * 0.48), s * 0.14), RGBA(0x3A3036), s * 0.06)
    fill(c, CGPath(roundedRect: CGRect(x: p.x - s * 0.5, y: body.maxY, width: s, height: s * 0.14),
                   cornerWidth: s * 0.05, cornerHeight: s * 0.05, transform: nil), RGBA(0x3A3036))
    snowCap(c, CGRect(x: p.x - s * 0.4, y: body.minY - s * 0.42, width: s * 0.8, height: s * 0.18))
}

func fenceWithSkis(_ c: CGContext, from x0: CGFloat, to x1: CGFloat, ground: CGFloat, rng: RNG) {
    let postH: CGFloat = 230
    let rails: [CGFloat] = [0.35, 0.7]
    for ry in rails {
        let rail = CGRect(x: x0, y: ground - postH * ry - 14, width: x1 - x0, height: 28)
        fillLinear(c, CGPath(roundedRect: rail, cornerWidth: 14, cornerHeight: 14, transform: nil),
                   [(0, Lodge.timber.lighter(0.2)), (1, Lodge.timber.darker(0.35))], P(0, rail.minY), P(0, rail.maxY))
        snowCap(c, CGRect(x: rail.minX + 10, y: rail.minY - 12, width: rail.width - 20, height: 16))
    }
    var x = x0 + 20
    while x < x1 {
        let post = CGRect(x: x - 20, y: ground - postH, width: 40, height: postH + 20)
        fillLinear(c, CGPath(roundedRect: post, cornerWidth: 16, cornerHeight: 16, transform: nil),
                   [(0, Lodge.timber.lighter(0.15)), (1, Lodge.timber.darker(0.3))], P(post.minX, 0), P(post.maxX, 0))
        snowCap(c, CGRect(x: post.minX, y: post.minY - 18, width: post.width, height: 26))
        x += 190
    }
    // A pair of skis and poles leaning on the fence.
    let skiBase = P(x0 + 140, ground + 20)
    for (k, col) in [Lodge.cranberry, Lodge.cranberry.lighter(0.15)].enumerated() {
        let rot = -0.18 + CGFloat(k) * 0.06
        var t = CGAffineTransform(translationX: skiBase.x + CGFloat(k) * 34, y: skiBase.y).rotated(by: rot)
        let ski = CGMutablePath()
        ski.move(to: P(-13, 0))
        ski.addLine(to: P(-13, -390))
        ski.addQuadCurve(to: P(10, -445), control: P(-13, -440))
        ski.addQuadCurve(to: P(13, -390), control: P(18, -420))
        ski.addLine(to: P(13, 0))
        ski.closeSubpath()
        let path = ski.copy(using: &t)!
        fillLinear(c, path, [(0, col.lighter(0.2)), (1, col.darker(0.2))], P(skiBase.x - 20, 0), P(skiBase.x + 40, 0))
        let stripe = CGMutablePath()
        stripe.move(to: P(0, -40)); stripe.addLine(to: P(0, -370))
        stroke(c, stripe.copy(using: &t)!, Lodge.cream.alpha(0.8), 5)
    }
    for k in 0..<2 {
        let pole = CGMutablePath()
        let bx = skiBase.x + 110 + CGFloat(k) * 26
        pole.move(to: P(bx, ground + 10)); pole.addLine(to: P(bx - 70, ground - 330))
        stroke(c, pole, RGBA(0x4A4048), 7)
        stroke(c, circle(P(bx - 6, ground - 20), 18), RGBA(0x4A4048), 5)
    }
}

func woodpile(_ c: CGContext, center p: CGPoint, _ r: CGFloat) {
    let rows: [Int] = [4, 3, 2]
    for (ri, n) in rows.enumerated() {
        for i in 0..<n {
            let x = p.x + (CGFloat(i) - CGFloat(n - 1) / 2) * r * 2.05
            let q = P(x, p.y - CGFloat(ri) * r * 1.8)
            fillRadial(c, circle(q, r), [(0, RGBA(0xEAC394)), (0.7, RGBA(0xCF9C68)), (0.88, RGBA(0x9A6A42)),
                                         (1, Lodge.timberDark)], center: q, radius: r)
            stroke(c, circle(q, r * 0.55), RGBA(0x9A6A42, 0.5), 2)
            stroke(c, circle(q, r * 0.25), RGBA(0x9A6A42, 0.4), 2)
        }
    }
    snowCap(c, CGRect(x: p.x - r * 2.2, y: p.y - r * 4.6, width: r * 4.4, height: r * 0.7))
}

func sled(_ c: CGContext, at p: CGPoint, _ s: CGFloat) {
    glowSpot(c, P(p.x, p.y + s * 0.05), s * 1.3, Lodge.snowShade.darker(0.3), 0.4, sy: 0.12)
    let runner = CGMutablePath()
    runner.move(to: P(p.x - s, p.y))
    runner.addLine(to: P(p.x + s * 0.75, p.y))
    runner.addCurve(to: P(p.x + s * 0.9, p.y - s * 0.38), control1: P(p.x + s * 1.1, p.y),
                    control2: P(p.x + s * 1.12, p.y - s * 0.3))
    runner.addQuadCurve(to: P(p.x + s * 0.72, p.y - s * 0.3), control: P(p.x + s * 0.7, p.y - s * 0.45))
    stroke(c, runner, Lodge.cranberry.darker(0.15), s * 0.06)
    for k in 0..<3 {
        let x = p.x - s * 0.7 + CGFloat(k) * s * 0.65
        let strut = CGMutablePath()
        strut.move(to: P(x, p.y)); strut.addLine(to: P(x, p.y - s * 0.28))
        stroke(c, strut, Lodge.cranberry.darker(0.15), s * 0.05)
    }
    for k in 0..<2 {
        let plank = CGRect(x: p.x - s * 1.05, y: p.y - s * (0.36 + CGFloat(k) * 0.11), width: s * 1.85, height: s * 0.1)
        fillLinear(c, CGPath(roundedRect: plank, cornerWidth: s * 0.05, cornerHeight: s * 0.05, transform: nil),
                   [(0, RGBA(0xD9A774)), (1, RGBA(0xA06E44))], P(0, plank.minY), P(0, plank.maxY))
    }
    let rope = CGMutablePath()
    rope.move(to: P(p.x + s * 0.8, p.y - s * 0.34))
    rope.addCurve(to: P(p.x + s * 1.2, p.y + s * 0.05), control1: P(p.x + s * 1.3, p.y - s * 0.5),
                  control2: P(p.x + s * 1.5, p.y - s * 0.05))
    stroke(c, rope, Lodge.cream.darker(0.15), s * 0.025)
}

func drawWinterLodge(_ c: CGContext, _ rng: RNG) {
    let horizonY = HF * 0.33
    // Dusk sky with a warm horizon.
    verticalBackground(c, [(0, Lodge.skyTop), (0.12, Lodge.skyMid), (0.23, Lodge.skyRose), (0.31, Lodge.horizon),
                           (0.36, Lodge.horizon)])
    glowSpot(c, P(WF * 0.62, horizonY), WF * 0.7, RGBA(0xFFD2A0), 0.55, sy: 0.45)
    layer(c, mask: calmStrong, glow: 4) { l in
        for _ in 0..<130 {
            let p = P(rng.range(0, WF), rng.range(0, HF * 0.2))
            fill(l, circle(p, rng.range(1, 2.6)), white.alpha(rng.range(0.35, 0.9) * (1 - p.y / (HF * 0.24))))
        }
        for _ in 0..<5 { sparkle(l, P(rng.range(0, WF), rng.range(0, HF * 0.12)), rng.range(9, 15), white) }
        let moon = P(WF * 0.17, HF * 0.08)
        glowSpot(l, moon, 260, RGBA(0xFFF0D8), 0.5)
        fill(l, circle(moon, 54), RGBA(0xFFF6E6))
        l.saveGState()
        l.setBlendMode(.clear)
        fill(l, circle(add(moon, P(24, -12)), 50), white)
        l.restoreGState()
    }
    // Distant soft mountains and tree line.
    layer(c, blur: 7) { l in
        let ridges: [(CGFloat, RGBA, CGFloat)] = [(0.25, RGBA(0x9E8FB8), 0.06), (0.29, RGBA(0x8A86B0), 0.045)]
        for (k, ridge) in ridges.enumerated() {
            let path = CGMutablePath()
            path.move(to: P(-50, HF * 0.4))
            var x: CGFloat = -50
            path.addLine(to: P(x, HF * ridge.0))
            while x < WF + 50 {
                let nx = x + rng.range(220, 380)
                let peak = HF * (ridge.0 - rng.range(0.2, 1.0) * ridge.2)
                path.addQuadCurve(to: P(nx, HF * ridge.0 + rng.range(-10, 10)), control: P((x + nx) / 2, peak))
                x = nx
            }
            path.addLine(to: P(WF + 50, HF * 0.4)); path.closeSubpath()
            fillLinear(l, path, [(0, ridge.1.lighter(k == 0 ? 0.25 : 0.15)), (1, ridge.1)], P(0, HF * (ridge.0 - 0.06)),
                       P(0, HF * 0.34))
        }
    }
    layer(c, blur: 3.5) { l in
        for _ in 0..<40 {
            let x = rng.range(-40, WF + 40)
            let h = rng.range(60, 130)
            pineTree(l, base: P(x, horizonY + 14), height: h, width: h * 0.5, color: RGBA(0x5E6A90),
                     snow: RGBA(0xD8D2E4), tiers: 4, rng: rng)
        }
    }
    // Snowfield: warm reflection near the lodge cooling to soft lavender, with broad drifts (no stripes).
    layer(c, blur: 2) { l in
        let field = CGMutablePath()
        field.move(to: P(-20, horizonY + 6))
        field.addCurve(to: P(WF + 20, horizonY - 10), control1: P(WF * 0.3, horizonY - 40), control2: P(WF * 0.6, horizonY + 34))
        field.addLine(to: P(WF + 20, HF + 20)); field.addLine(to: P(-20, HF + 20)); field.closeSubpath()
        fillLinear(l, field, [(0, RGBA(0xF6DCCB)), (0.14, RGBA(0xCDBFD4)), (0.5, RGBA(0xA3A2C4)),
                              (1, RGBA(0xAFADCA))], P(0, horizonY), P(0, HF))
    }
    layer(c, blur: 30, alpha: 0.75) { l in
        let drifts: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.18, 0.5, 520, 70, -0.08), (0.8, 0.58, 560, 80, 0.06), (0.35, 0.74, 640, 90, 0.05),
            (0.72, 0.86, 600, 90, -0.06)]
        for d in drifts {
            fill(l, ellipse(P(WF * d.0, HF * d.1), d.2, d.3, rot: d.4), white.alpha(0.22))
            fill(l, ellipse(P(WF * d.0 + 40, HF * d.1 + d.3 * 0.9), d.2 * 0.9, d.3 * 0.5, rot: d.4),
                 Lodge.snowShade.darker(0.15).alpha(0.3))
        }
    }
    // Golden-hour warmth spilling from the lodge side, cooler dusk shadow in the foreground.
    glowSpot(c, P(WF * 0.67, horizonY + 30), WF * 0.95, RGBA(0xF6B98A), 0.32, sy: 0.6)
    fillLinear(c, nil, [(0, RGBA(0x6E6C9C, 0)), (1, RGBA(0x6E6C9C, 0.38))], P(0, HF * 0.55), P(0, HF))
    centerLight(c, RGBA(0xE8C0A8), 0.2, cy: 0.58, r: 0.45)
    // The lodge, upper right, with fairy lights and chimney smoke.
    let lodgeBase = P(WF * 0.67, HF * 0.325)
    let lodgeW: CGFloat = 540
    layer(c, blur: 32, alpha: 0.7) { l in
        var p = P(lodgeBase.x + lodgeW * 0.26, lodgeBase.y - lodgeW * 0.95)
        for i in 0..<7 {
            let r = 22 + CGFloat(i) * 10
            fill(l, circle(p, r), RGBA(0xEDE4EC, 0.6 - CGFloat(i) * 0.06))
            p = add(p, P(-rng.range(34, 54), -rng.range(22, 34)))
        }
    }
    layer(c, blur: 1.6) { l in lodge(l, base: lodgeBase, width: lodgeW, rng: rng) }
    layer(c, glow: 8, glowAlpha: 1.0) { l in
        let apex = P(lodgeBase.x, lodgeBase.y - lodgeW * 0.44 - lodgeW * 0.42 + lodgeW * 0.03)
        let eaveL = P(lodgeBase.x - lodgeW * 0.64, lodgeBase.y - lodgeW * 0.44 + lodgeW * 0.12)
        let eaveR = P(lodgeBase.x + lodgeW * 0.64, lodgeBase.y - lodgeW * 0.44 + lodgeW * 0.12)
        fairyLights(l, swag(from: eaveL, to: apex, sag: 22, spacing: 30), bulb: 4.5)
        fairyLights(l, swag(from: apex, to: eaveR, sag: 22, spacing: 30), bulb: 4.5)
    }
    // Snowy pines framing both edges (mid then near).
    layer(c, blur: 3) { l in
        let mids: [(CGFloat, CGFloat, CGFloat)] = [(0.22, 0.47, 380), (0.3, 0.44, 260), (0.12, 0.5, 520),
                                                   (0.9, 0.52, 480), (0.98, 0.46, 360)]
        for m in mids {
            pineTree(l, base: P(WF * m.0, HF * m.1), height: m.2, width: m.2 * 0.52, color: RGBA(0x3E6062),
                     snow: RGBA(0xEDEAF2), tiers: 6, rng: rng, irregularSnow: true)
        }
    }
    layer(c, blur: 1.4) { l in
        let nears: [(CGFloat, CGFloat, CGFloat)] = [(0.02, 1.02, 1650), (0.13, 1.03, 1050), (0.985, 1.02, 1560),
                                                    (0.89, 1.04, 880)]
        for n in nears {
            pineTree(l, base: P(WF * n.0, HF * n.1), height: n.2, width: n.2 * 0.46, color: Lodge.pine,
                     snow: RGBA(0xF6F3F6), tiers: 7, rng: rng, irregularSnow: true)
        }
    }
    // Nostalgic props in the bottom corners.
    layer(c, blur: 1.5) { l in
        fenceWithSkis(l, from: WF * 0.64, to: WF + 30, ground: HF * 0.92, rng: rng)
        woodpile(l, center: P(WF * 0.9, HF * 0.985), 30)
        sled(l, at: P(WF * 0.7, HF * 0.99), 120)
        snowman(l, base: P(WF * 0.15, HF * 0.975), 105)
        porchLantern(l, at: P(WF * 0.31, HF * 0.985), 66)
    }
    // Gently falling snow, sparse through the middle.
    layer(c, blur: 1.5, mask: calmSoft) { l in
        for _ in 0..<220 {
            let p = edgePoint(rng, avoid: 0.7)
            fill(l, circle(p, rng.range(1.8, 4.2)), white.alpha(rng.range(0.5, 0.9)))
        }
    }
    layer(c, blur: 7, mask: calmStrong) { l in
        for _ in 0..<36 { fill(l, circle(edgePoint(rng), rng.range(7, 13)), white.alpha(rng.range(0.4, 0.7))) }
    }
    dreamyFinish(c, haze: Lodge.cream, lift: RGBA(0x2A2234), vignetteColor: RGBA(0x1E1830))
}

/// Storybook finish: bloom, soft-focus borders, gently lifted blacks, a haze and a vignette.
func dreamyFinish(_ c: CGContext, haze: RGBA, lift: RGBA, vignetteColor: RGBA) {
    guard let snapshot = c.makeImage() else { fatalError("snapshot failed") }
    let bloom = blurred(snapshot, 22)
    let soft = blurred(snapshot, 10)
    let edges = makeMask { m in
        m.setFillColor(gray: 1, alpha: 1)
        m.fill(fullRect)
        m.translateBy(x: WF / 2, y: HF / 2)
        m.scaleBy(x: WF * 0.5, y: HF * 0.5)
        let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(), colorComponents: [0, 1, 0, 1, 1, 1],
                           locations: [0, 0.72, 1], count: 3)!
        m.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1.32,
                             options: [.drawsAfterEndLocation])
    }
    c.saveGState()
    unflip(c)
    c.saveGState()
    c.clip(to: fullRect, mask: edges)
    c.draw(soft, in: fullRect)
    c.restoreGState()
    c.setBlendMode(.screen)
    c.setAlpha(0.12)
    c.draw(bloom, in: fullRect)
    c.restoreGState()
    c.saveGState()
    c.setBlendMode(.lighten)
    fill(c, CGPath(rect: fullRect, transform: nil), lift)
    c.restoreGState()
    c.saveGState()
    c.translateBy(x: WF / 2, y: HF / 2)
    c.scaleBy(x: 1, y: HF / WF)
    let stops: Stops = [(0, haze.alpha(0)), (0.66, haze.alpha(0)), (0.9, haze.alpha(0.08)), (1, haze.alpha(0.18))]
    c.drawRadialGradient(gradient(stops), startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: WF * 0.72,
                         options: [.drawsAfterEndLocation])
    c.restoreGState()
    finish(c, vignetteStrength: 0.42, vignetteColor: vignetteColor, grain: 0.06)
}

// MARK: - Registry

let backdrops: [Backdrop] = [
    Backdrop(id: "new-years-eve", name: "Midnight Gold", category: "holidays", draw: drawNewYear),
    Backdrop(id: "lunar-new-year", name: "Lunar New Year Lanterns", category: "holidays", draw: drawLunarNewYear),
    Backdrop(id: "valentines-hearts", name: "Valentine Hearts", category: "holidays", draw: drawValentine),
    Backdrop(id: "st-patricks", name: "Lucky Shamrocks", category: "holidays", draw: drawStPatricks),
    Backdrop(id: "easter-spring", name: "Spring Easter", category: "holidays", draw: drawEaster),
    Backdrop(id: "fourth-of-july", name: "Stars & Stripes", category: "holidays", draw: drawFourthOfJuly),
    Backdrop(id: "halloween-night", name: "Halloween Night", category: "holidays", draw: drawHalloween),
    Backdrop(id: "diwali-lights", name: "Diwali Lights", category: "holidays", draw: drawDiwali),
    Backdrop(id: "thanksgiving-autumn", name: "Autumn Harvest", category: "holidays", draw: drawThanksgiving),
    Backdrop(id: "hanukkah-lights", name: "Hanukkah Lights", category: "holidays", draw: drawHanukkah),
    Backdrop(id: "christmas-snow", name: "Snowy Christmas", category: "holidays", draw: drawChristmas),
    Backdrop(id: "winter-snowflakes", name: "Winter Wonderland", category: "holidays", draw: drawWinter),
    Backdrop(id: "birthday-balloons", name: "Birthday Balloons", category: "birthday", draw: drawBalloons),
    Backdrop(id: "birthday-confetti", name: "Confetti Party", category: "birthday", draw: drawConfettiParty),
    Backdrop(id: "birthday-rainbow", name: "Rainbow Stars", category: "birthday", draw: drawRainbow),
    Backdrop(id: "birthday-winter-lodge", name: "Winter Lodge", category: "birthday", draw: drawWinterLodge),
    Backdrop(id: "anniversary-gold", name: "Golden Bokeh", category: "anniversary", draw: drawGoldBokeh),
    Backdrop(id: "anniversary-roses", name: "Red Roses", category: "anniversary", draw: drawRoses),
    Backdrop(id: "anniversary-silver", name: "Silver Elegance", category: "anniversary", draw: drawSilver),
]

// MARK: - Output

func writeJPEG(_ ctx: CGContext, to url: URL) {
    guard let img = ctx.makeImage() else { fatalError("render failed") }
    // Flatten to 8-bit opaque RGB for the JPEG encoder.
    let flat = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(img, in: fullRect)
    guard let out = flat.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
        fatalError("cannot create \(url.path)")
    }
    CGImageDestinationAddImage(dest, out, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("cannot write \(url.path)") }
}

func jsonEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
}

func writeManifest(to url: URL) throws {
    let rows = backdrops.map { b in
        "  { \"id\": \"\(jsonEscape(b.id))\", \"name\": \"\(jsonEscape(b.name))\", " +
            "\"category\": \"\(b.category)\", \"file\": \"backdrop-\(jsonEscape(b.id)).jpg\" }"
    }
    let json = "[\n" + rows.joined(separator: ",\n") + "\n]\n"
    _ = try JSONSerialization.jsonObject(with: Data(json.utf8))  // sanity check
    try json.write(to: url, atomically: true, encoding: .utf8)
}

func main() throws {
    let scriptURL = URL(fileURLWithPath: #filePath)
    let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    let outDir = repoRoot.appendingPathComponent("Photobooth/Resources", isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    var only: Set<String>? = nil
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--only"), i + 1 < args.count {
        only = Set(args[i + 1].split(separator: ",").map(String.init))
    }
    let ids = backdrops.map { $0.id }
    precondition(Set(ids).count == ids.count, "duplicate backdrop ids")

    for b in backdrops where only?.contains(b.id) ?? true {
        let start = Date()
        let ctx = makeCanvas()
        b.draw(ctx, RNG(b.id))
        let url = outDir.appendingPathComponent("backdrop-\(b.id).jpg")
        writeJPEG(ctx, to: url)
        print(String(format: "  %-22@ %.1fs", b.id as NSString, Date().timeIntervalSince(start)))
    }
    let manifest = outDir.appendingPathComponent("backdrops.json")
    try writeManifest(to: manifest)
    print("Wrote \(backdrops.count) entries to \(manifest.path)")
}

do { try main() } catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}
