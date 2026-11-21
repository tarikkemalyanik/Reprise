#!/usr/bin/env swift
// Generates AppIcon.iconset for Reprise.
// Run from project root:  swift tools/make_icon.swift
// Then:                   iconutil -c icns AppIcon.iconset -o AppIcon.icns
//
// The mascot ("Loop"): a smiling face inside a clockwise replay arrow on a
// coral-to-crimson tile. Geometry below is normalized and y-DOWN so it reads
// the same as the SwiftUI `BrandMark` (VisualEffects.swift) — keep in sync.
import AppKit
import CoreGraphics

enum Mascot {
    static let corner: CGFloat = 0.2237
    static let bgTop = (r: 1.000, g: 0.439, b: 0.337)        // #FF7056
    static let bgBottom = (r: 0.839, g: 0.118, b: 0.251)     // #D61E40
    static let center = CGPoint(x: 0.5, y: 0.515)
    static let ringRadius: CGFloat = 0.300
    static let ringWidth: CGFloat = 0.086
    /// Degrees, y-down, clockwise from +x. The arc runs clockwise from start
    /// to end; the arrowhead sits at the end.
    static let arcStart: CGFloat = 252
    static let arcEnd: CGFloat = 198 + 360
    static let headHalf: CGFloat = 0.092
    static let headLength: CGFloat = 0.112
    static let faceRadius: CGFloat = 0.208
    static let cream = (r: 1.000, g: 0.965, b: 0.933)        // #FFF6EE
    static let creamShade = (r: 1.000, g: 0.886, b: 0.831)   // #FFE2D4
    static let ink = (r: 0.227, g: 0.063, b: 0.118)          // #3A101E
    static let blush = (r: 1.000, g: 0.502, b: 0.502)
    static let eyeDX: CGFloat = 0.072, eyeY: CGFloat = 0.495
    static let eyeW: CGFloat = 0.046, eyeH: CGFloat = 0.062
    static let smileY: CGFloat = 0.575, smileW: CGFloat = 0.058
    static let smileDip: CGFloat = 0.040, smileThickness: CGFloat = 0.020
    static let blushDX: CGFloat = 0.118, blushY: CGFloat = 0.556
}

func color(_ c: (r: Double, g: Double, b: Double), _ a: CGFloat = 1) -> CGColor {
    CGColor(red: c.r, green: c.g, blue: c.b, alpha: a)
}

/// Draws the full-bleed artwork into `ctx` inside a `side`×`side` square at
/// the origin (CG is y-up, so every normalized y is flipped).
func drawArtwork(ctx: CGContext, side s: CGFloat) {
    let cs = CGColorSpaceCreateDeviceRGB()
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: (1 - y) * s) }
    func rect(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat) -> CGRect {
        CGRect(x: (cx - w / 2) * s, y: (1 - cy - h / 2) * s, width: w * s, height: h * s)
    }

    // ── Tile
    let tile = CGPath(roundedRect: CGRect(x: 0, y: 0, width: s, height: s),
                      cornerWidth: Mascot.corner * s, cornerHeight: Mascot.corner * s, transform: nil)
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    if let g = CGGradient(colorsSpace: cs,
                          colors: [color(Mascot.bgTop), color(Mascot.bgBottom)] as CFArray,
                          locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: pt(0, 0), end: pt(1, 1), options: [])
    }
    // Soft top glow.
    if let g = CGGradient(colorsSpace: cs,
                          colors: [CGColor(gray: 1, alpha: 0.20), CGColor(gray: 1, alpha: 0)] as CFArray,
                          locations: [0, 1]) {
        ctx.drawRadialGradient(g, startCenter: pt(0.5, -0.05), startRadius: 0,
                               endCenter: pt(0.5, -0.05), endRadius: 0.62 * s, options: [])
    }

    // ── Mascot silhouette (ring + arrowhead + face). Each part is filled on
    // its own — overlapping subpaths in one path could cancel out under the
    // winding rule — inside a transparency layer so they share one shadow.
    let c = Mascot.center
    let outer = Mascot.ringRadius + Mascot.ringWidth / 2
    let inner = Mascot.ringRadius - Mascot.ringWidth / 2
    let steps = 160
    func angle(_ i: Int) -> CGFloat {
        (Mascot.arcStart + (Mascot.arcEnd - Mascot.arcStart) * CGFloat(i) / CGFloat(steps)) * .pi / 180
    }
    let ring = CGMutablePath()
    ring.move(to: pt(c.x + outer * cos(angle(0)), c.y + outer * sin(angle(0))))
    for i in 1...steps {
        ring.addLine(to: pt(c.x + outer * cos(angle(i)), c.y + outer * sin(angle(i))))
    }
    for i in stride(from: steps, through: 0, by: -1) {
        ring.addLine(to: pt(c.x + inner * cos(angle(i)), c.y + inner * sin(angle(i))))
    }
    ring.closeSubpath()
    // Round cap at the tail.
    let a0 = Mascot.arcStart * .pi / 180
    let tailCap = rect(cx: c.x + Mascot.ringRadius * cos(a0), cy: c.y + Mascot.ringRadius * sin(a0),
                       w: Mascot.ringWidth, h: Mascot.ringWidth)
    // Arrowhead along the clockwise tangent at the head.
    let a1 = Mascot.arcEnd * .pi / 180
    let ex = c.x + Mascot.ringRadius * cos(a1), ey = c.y + Mascot.ringRadius * sin(a1)
    let tx = -sin(a1), ty = cos(a1)       // tangent, y-down
    let nx = cos(a1), ny = sin(a1)        // outward normal
    let bx = ex - tx * 0.012, by = ey - ty * 0.012
    let head = CGMutablePath()
    head.move(to: pt(ex + tx * Mascot.headLength, ey + ty * Mascot.headLength))
    head.addLine(to: pt(bx + nx * Mascot.headHalf, by + ny * Mascot.headHalf))
    head.addLine(to: pt(bx - nx * Mascot.headHalf, by - ny * Mascot.headHalf))
    head.closeSubpath()
    let faceRect = rect(cx: c.x, cy: c.y, w: Mascot.faceRadius * 2, h: Mascot.faceRadius * 2)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -0.018 * s), blur: 0.036 * s,
                  color: CGColor(red: 0.43, green: 0, blue: 0.10, alpha: 0.38))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setFillColor(color(Mascot.cream))
    ctx.addPath(ring); ctx.fillPath()
    ctx.fillEllipse(in: tailCap)
    ctx.addPath(head); ctx.fillPath()
    ctx.fillEllipse(in: faceRect)
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // ── Face shading
    ctx.saveGState()
    ctx.addEllipse(in: faceRect)
    ctx.clip()
    let mid = (r: Mascot.cream.r + (Mascot.creamShade.r - Mascot.cream.r) * 0.33,
               g: Mascot.cream.g + (Mascot.creamShade.g - Mascot.cream.g) * 0.33,
               b: Mascot.cream.b + (Mascot.creamShade.b - Mascot.cream.b) * 0.33)
    if let g = CGGradient(colorsSpace: cs,
                          colors: [color(Mascot.cream), color(mid), color(Mascot.creamShade)] as CFArray,
                          locations: [0, 0.5, 1]) {
        ctx.drawLinearGradient(g, start: pt(0.5, c.y - Mascot.faceRadius),
                               end: pt(0.5, c.y + Mascot.faceRadius), options: [])
    }
    // Blush
    for side: CGFloat in [-1, 1] {
        let center = pt(c.x + side * Mascot.blushDX, Mascot.blushY)
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: 1, y: 0.62)
        if let g = CGGradient(colorsSpace: cs,
                              colors: [color(Mascot.blush, 0.45), color(Mascot.blush, 0)] as CFArray,
                              locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: 0.042 * s, options: [])
        }
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // ── Eyes with catch-lights
    for side: CGFloat in [-1, 1] {
        let x = c.x + side * Mascot.eyeDX
        ctx.setFillColor(color(Mascot.ink))
        ctx.fillEllipse(in: rect(cx: x, cy: Mascot.eyeY, w: Mascot.eyeW, h: Mascot.eyeH))
        let hr = Mascot.eyeW * 0.2
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fillEllipse(in: rect(cx: x - Mascot.eyeW * 0.16, cy: Mascot.eyeY - Mascot.eyeH * 0.2,
                                 w: hr * 2, h: hr * 2))
    }

    // ── Smile
    ctx.setStrokeColor(color(Mascot.ink))
    ctx.setLineWidth(Mascot.smileThickness * s)
    ctx.setLineCap(.round)
    ctx.move(to: pt(c.x - Mascot.smileW, Mascot.smileY))
    ctx.addQuadCurve(to: pt(c.x + Mascot.smileW, Mascot.smileY),
                     control: pt(c.x, Mascot.smileY + Mascot.smileDip * 2))
    ctx.strokePath()

    ctx.restoreGState()
}

/// Renders one icon size on Apple's macOS grid: an 824/1024 tile centred on
/// the canvas with a soft drop shadow, so the Dock shows it at native scale.
func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let pixels = Int(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    ) else { fatalError("rep failed") }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let tile = (size * 824 / 1024).rounded()
    let offset = ((size - tile) / 2).rounded(.down)

    // Tile drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.012), blur: size * 0.028,
                  color: CGColor(gray: 0, alpha: 0.32))
    ctx.addPath(CGPath(roundedRect: CGRect(x: offset, y: offset, width: tile, height: tile),
                       cornerWidth: Mascot.corner * tile, cornerHeight: Mascot.corner * tile, transform: nil))
    ctx.setFillColor(color(Mascot.bgBottom))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.translateBy(x: offset, y: offset)
    drawArtwork(ctx: ctx, side: tile)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func savePNG(rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "png", code: 1)
    }
    try data.write(to: url)
}

let sizes: [(name: String, side: CGFloat)] = [
    ("icon_16x16.png",        16),
    ("icon_16x16@2x.png",     32),
    ("icon_32x32.png",        32),
    ("icon_32x32@2x.png",     64),
    ("icon_128x128.png",     128),
    ("icon_128x128@2x.png",  256),
    ("icon_256x256.png",     256),
    ("icon_256x256@2x.png",  512),
    ("icon_512x512.png",     512),
    ("icon_512x512@2x.png", 1024),
]

let cwd = FileManager.default.currentDirectoryPath
let iconset = URL(fileURLWithPath: cwd).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for (name, side) in sizes {
    let rep = drawIcon(size: side)
    let url = iconset.appendingPathComponent(name)
    try savePNG(rep: rep, to: url)
    print("✓ \(name)  (\(Int(side))×\(Int(side)))")
}

print("\n→ AppIcon.iconset written.")
