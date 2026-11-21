import SwiftUI
import AppKit

// MARK: - Brand design tokens

enum Brand {
    /// Quiet, opaque content surfaces keep the workspace legible in either appearance.
    static let canvas = adaptiveGray(light: 0.975, dark: 0.115)
    static let surface = adaptiveGray(light: 1.0, dark: 0.155)
    static let sidebar = adaptiveGray(light: 0.945, dark: 0.135)
    static let hairline = Color.primary.opacity(0.09)

    private static func adaptiveGray(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(white: isDark ? dark : light, alpha: 1)
        })
    }

    // Signature red — richer, more confident (rec scale)
    static let red400 = Color(red: 0.961, green: 0.329, blue: 0.329) // #f55454
    static let red500 = Color(red: 0.906, green: 0.169, blue: 0.169) // #e72b2b
    static let red600 = Color(red: 0.800, green: 0.122, blue: 0.122) // #cc1f1f
    static let red700 = Color(red: 0.678, green: 0.094, blue: 0.094) // #ad1818

    static let redTop    = red400
    static let redBottom = red600

    /// The signature record-button gradient (#f55454 → #cc1f1f).
    static var redGradient: LinearGradient {
        LinearGradient(colors: [red400, red600], startPoint: .top, endPoint: .bottom)
    }

    /// A flat tint approximating the brand red, for tinting Liquid Glass.
    static let redTint = Color(red: 0.88, green: 0.22, blue: 0.22)

    // Signal accents — modern, vibrant but harmonious (oklch → sRGB approximations)
    static let sigBlue   = Color(red: 0.22, green: 0.48, blue: 0.96)
    static let sigGreen  = Color(red: 0.16, green: 0.72, blue: 0.45)
    static let sigAmber  = Color(red: 0.95, green: 0.68, blue: 0.20)
    static let sigViolet = Color(red: 0.58, green: 0.38, blue: 0.95)
    static let sigTeal   = Color(red: 0.22, green: 0.72, blue: 0.80)
    static let sigPink   = Color(red: 0.95, green: 0.36, blue: 0.62)

    /// Named accent (from `SavedMacro.accent`) → a vibrant signal color.
    static func accent(_ name: String?) -> Color {
        switch name?.lowercased() {
        case "red":    return red500
        case "orange", "amber": return sigAmber
        case "yellow": return sigAmber
        case "green":  return sigGreen
        case "teal":   return sigTeal
        case "blue":   return sigBlue
        case "indigo", "violet", "purple": return sigViolet
        case "pink":   return sigPink
        case "gray", "grey": return Color(white: 0.55)
        default:       return red500
        }
    }

    /// Event-kind → signal color (the design's waveform legend).
    static func eventColor(_ kind: RecordedEvent.Kind, dark: Bool = true) -> Color {
        switch kind {
        case .leftMouseDown, .leftMouseUp:       return sigGreen          // click
        case .rightMouseDown, .rightMouseUp:     return sigAmber          // right-click
        case .otherMouseDown, .otherMouseUp:     return sigAmber
        case .keyDown, .keyUp, .flagsChanged:    return sigBlue           // key
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                                                 return sigViolet          // drag
        case .scrollWheel:                       return sigTeal           // scroll
        case .mouseMoved:                        return Color.primary.opacity(0.22) // move
        }
    }

    /// Whether an event kind is an "impact" (taller tick) vs a move.
    static func isImpact(_ kind: RecordedEvent.Kind) -> Bool {
        switch kind {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return false
        default:
            return true
        }
    }

    /// The one spring used for state changes app-wide — consistent motion.
    static let spring = Animation.spring(response: 0.3, dampingFraction: 0.85)

    /// Builds a configured Liquid Glass variant. macOS 26+ only.
    @available(macOS 26.0, *)
    static func glass(tint: Color? = nil, interactive: Bool = false) -> Glass {
        var g: Glass = .regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

// MARK: - Liquid Glass (macOS 26+) with graceful fallback

extension View {
    /// Prominent, tinted capsule control: interactive tinted Liquid Glass on
    /// macOS 26+, a tinted gradient capsule on earlier systems. Reserved for the
    /// app's primary actions (e.g. the Record button) — glass belongs to the
    /// floating control layer, used sparingly.
    @ViewBuilder
    func prominentGlassCapsule(tint: Color, gradientFallback: [Color]? = nil) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(Brand.glass(tint: tint, interactive: true), in: Capsule(style: .continuous))
        } else {
            background(
                Capsule(style: .continuous)
                    .fill(LinearGradient(
                        colors: gradientFallback ?? [tint.opacity(0.95), tint.opacity(0.78)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
                    )
                    .shadow(color: tint.opacity(0.30), radius: 3, x: 0, y: 2)
            )
        }
    }
}

// MARK: - Wordmark

/// The "Reprise" wordmark — an italic serif "Re" (once more) in brand red
/// leading into a semibold "prise".
struct Wordmark: View {
    var size: CGFloat = 13
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.01) {
            Text("Re")
                .font(.system(size: size * 1.25, weight: .medium, design: .serif))
                .italic()
                .foregroundStyle(Brand.red500)
            Text("prise")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.primary)
                .tracking(-0.2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reprise")
    }
}

// MARK: - Material backgrounds (NSVisualEffectView)

/// Wraps NSVisualEffectView so SwiftUI views get real macOS vibrancy/translucency.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .followsWindowActiveState
    var isEmphasized: Bool = false

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = state
        v.isEmphasized = isEmphasized
        v.autoresizingMask = [.width, .height]
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        nsView.isEmphasized = isEmphasized
    }
}

// MARK: - Card styles

extension View {
    /// Subtle layered card on top of vibrancy — adapts to light/dark.
    func cardSurface(cornerRadius: CGFloat = 12) -> some View {
        modifier(CardSurface(cornerRadius: cornerRadius))
    }

    /// Pointer-aware depth shared by the app's interactive surfaces. The view
    /// tilts toward the cursor, lifts, catches a soft specular highlight, and
    /// casts a deeper contact shadow. `intensity` lets tiny controls stay crisp
    /// while cards use a broader, slower motion.
    func interactiveLift3D(intensity: CGFloat = 1, cornerRadius: CGFloat = 8) -> some View {
        modifier(InteractiveLift3D(intensity: intensity, cornerRadius: cornerRadius))
    }
}

private struct CardSurface: ViewModifier {
    let cornerRadius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    )
            )
    }
}

// MARK: - Pointer-aware 3D interaction

private struct InteractiveLift3D: ViewModifier {
    let intensity: CGFloat
    let cornerRadius: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @State private var pointer = CGPoint.zero
    @State private var surfaceSize = CGSize.zero

    private var visuallyActive: Bool { hovered && isEnabled }
    private var motionActive: Bool { visuallyActive && !reduceMotion }

    private var normalizedX: CGFloat {
        guard surfaceSize.width > 0 else { return 0 }
        return max(-1, min(1, (pointer.x / surfaceSize.width - 0.5) * 2))
    }

    private var normalizedY: CGFloat {
        guard surfaceSize.height > 0 else { return 0 }
        return max(-1, min(1, (pointer.y / surfaceSize.height - 0.5) * 2))
    }

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { surfaceSize = proxy.size }
                        .onChange(of: proxy.size) { _, newSize in surfaceSize = newSize }
                }
            )
            .scaleEffect(motionActive ? 1 + 0.022 * intensity : 1)
            .rotation3DEffect(
                .degrees(motionActive ? Double(-normalizedY * 4.2 * intensity) : 0),
                axis: (x: 1, y: 0, z: 0),
                anchor: .center,
                perspective: 0.72
            )
            .rotation3DEffect(
                .degrees(motionActive ? Double(normalizedX * 5.0 * intensity) : 0),
                axis: (x: 0, y: 1, z: 0),
                anchor: .center,
                perspective: 0.72
            )
            .rotationEffect(.degrees(motionActive ? Double(normalizedX * 0.35 * intensity) : 0))
            .offset(y: motionActive ? -2.0 * intensity : 0)
            .brightness(visuallyActive ? 0.025 * intensity : 0)
            .contrast(visuallyActive ? 1.015 : 1)
            .shadow(
                color: .black.opacity(visuallyActive ? 0.22 * intensity : 0),
                radius: visuallyActive ? 7 * intensity : 0,
                x: motionActive ? normalizedX * -1.5 * intensity : 0,
                y: visuallyActive ? 4 * intensity : 0
            )
            .shadow(
                color: .white.opacity(visuallyActive ? 0.10 * intensity : 0),
                radius: visuallyActive ? 1.5 * intensity : 0,
                x: motionActive ? normalizedX * intensity : 0,
                y: visuallyActive ? -1 * intensity : 0
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.13), .white.opacity(0.025), .clear],
                            startPoint: UnitPoint(
                                x: max(0, min(1, 0.28 + normalizedX * 0.18)),
                                y: max(0, min(1, 0.08 + normalizedY * 0.12))
                            ),
                            endPoint: .bottomTrailing
                        )
                    )
                    .opacity(visuallyActive ? intensity : 0)
                    .blendMode(.screen)
                    .allowsHitTesting(false)
            }
            .zIndex(visuallyActive ? 20 : 0)
            .animation(.spring(response: 0.32, dampingFraction: 0.68), value: hovered)
            .animation(.easeOut(duration: 0.075), value: pointer)
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    pointer = location
                    hovered = isEnabled
                case .ended:
                    hovered = false
                    pointer = CGPoint(x: surfaceSize.width / 2, y: surfaceSize.height / 2)
                }
            }
    }
}

// MARK: - Press response (paired with interactiveLift3D)

struct HoverPressButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressScale : 1)
            .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
            .brightness(configuration.isPressed ? -0.035 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Key-cap chip (chiseled, multi-size, glass variant)

struct KeyCapView: View {
    enum Size { case sm, md, lg }
    enum Variant { case standard, glass }

    let text: String
    var size: Size = .md
    var variant: Variant = .standard
    @Environment(\.colorScheme) private var scheme

    private var height: CGFloat { size == .sm ? 18 : (size == .lg ? 28 : 22) }
    private var minW: CGFloat   { size == .sm ? 18 : (size == .lg ? 30 : 22) }
    private var font: CGFloat   { size == .sm ? 10 : (size == .lg ? 13 : 11) }
    private var radius: CGFloat { size == .sm ? 4 : 6 }

    var body: some View {
        Text(text)
            .font(.system(size: font, weight: .semibold, design: .monospaced))
            .foregroundStyle(variant == .glass ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(minWidth: minW, minHeight: height)
            .padding(.horizontal, size == .lg ? 8 : (size == .sm ? 5 : 6))
            .background(background)
            .accessibilityLabel("Shortcut \(text)")
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if variant == .glass {
            shape.fill(Color.white.opacity(0.16))
                .overlay(shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5))
                .overlay(shape.fill(LinearGradient(
                    colors: [Color.white.opacity(0.20), .clear],
                    startPoint: .top, endPoint: .center)))
        } else {
            let isDark = scheme == .dark
            shape
                .fill(LinearGradient(
                    colors: isDark
                        ? [Color(red: 0.165, green: 0.176, blue: 0.212), Color(red: 0.122, green: 0.133, blue: 0.161)]
                        : [.white, Color(red: 0.933, green: 0.941, blue: 0.957)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(
                    isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.20), lineWidth: 0.5))
                .overlay(   // top inner highlight
                    shape.fill(LinearGradient(
                        colors: [Color.white.opacity(isDark ? 0.10 : 0.80), .clear],
                        startPoint: .top, endPoint: .center)).blendMode(.plusLighter).opacity(0.6))
                .shadow(color: .black.opacity(isDark ? 0.40 : 0.10), radius: 0, x: 0, y: 1)
        }
    }
}

// MARK: - Pulsing record dot

struct RecDot: View {
    var size: CGFloat = 8
    var color: Color = Brand.red500
    var glassWhite: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let c = glassWhite ? Color.white : color
        ZStack {
            Circle()
                .stroke(c.opacity(0.55), lineWidth: 1.5)
                .scaleEffect(!reduceMotion && pulse ? 2.2 : 1.0)
                .opacity(reduceMotion ? 0.45 : (pulse ? 0 : 0.8))
            Circle()
                .fill(c)
                .shadow(color: c.opacity(0.6), radius: size * 0.6)
        }
        .frame(width: size, height: size)
        .onAppear { pulse = !reduceMotion }
        .onChange(of: reduceMotion) { _, reduced in pulse = !reduced }
        .animation(
            reduceMotion ? nil : .easeOut(duration: 1.6).repeatForever(autoreverses: false),
            value: pulse
        )
        .accessibilityHidden(true)
    }
}

// MARK: - Brand mark ("Loop": a smiling face inside a replay arrow)

/// The Reprise mascot. Geometry is normalized and y-down, identical to the
/// app icon generator (tools/make_icon.swift) — keep the two in sync.
struct BrandMark: View {
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    private enum G {
        static let corner: CGFloat = 0.2237
        static let bgTop = Color(red: 1.000, green: 0.439, blue: 0.337)      // #FF7056
        static let bgBottom = Color(red: 0.839, green: 0.118, blue: 0.251)   // #D61E40
        static let center = CGPoint(x: 0.5, y: 0.515)
        static let ringRadius: CGFloat = 0.300
        static let ringWidth: CGFloat = 0.086
        static let arcStart: CGFloat = 252          // degrees, clockwise from +x
        static let arcEnd: CGFloat = 198 + 360
        static let headHalf: CGFloat = 0.092
        static let headLength: CGFloat = 0.112
        static let faceRadius: CGFloat = 0.208
        static let cream = Color(red: 1.000, green: 0.965, blue: 0.933)      // #FFF6EE
        static let creamMid = Color(red: 1.000, green: 0.938, blue: 0.899)
        static let creamShade = Color(red: 1.000, green: 0.886, blue: 0.831) // #FFE2D4
        static let ink = Color(red: 0.227, green: 0.063, blue: 0.118)        // #3A101E
        static let blush = Color(red: 1.000, green: 0.502, blue: 0.502)
        static let shadow = Color(red: 0.43, green: 0, blue: 0.10)
    }

    var body: some View {
        Canvas { ctx, canvas in
            let s = canvas.width
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            let c = G.center

            // Tile
            let tile = Path(roundedRect: CGRect(origin: .zero, size: canvas),
                            cornerRadius: G.corner * s, style: .continuous)
            ctx.fill(tile, with: .linearGradient(Gradient(colors: [G.bgTop, G.bgBottom]),
                                                 startPoint: .zero, endPoint: pt(1, 1)))
            var glow = ctx
            glow.clip(to: tile)
            glow.fill(tile, with: .radialGradient(Gradient(colors: [.white.opacity(0.20), .white.opacity(0)]),
                                                  center: pt(0.5, -0.05), startRadius: 0, endRadius: 0.62 * s))

            // Silhouette: ring, tail cap, arrowhead and face share one shadow.
            let steps = 96
            func angle(_ i: Int) -> CGFloat {
                (G.arcStart + (G.arcEnd - G.arcStart) * CGFloat(i) / CGFloat(steps)) * .pi / 180
            }
            let outer = G.ringRadius + G.ringWidth / 2
            let inner = G.ringRadius - G.ringWidth / 2
            var ring = Path()
            ring.move(to: pt(c.x + outer * cos(angle(0)), c.y + outer * sin(angle(0))))
            for i in 1...steps { ring.addLine(to: pt(c.x + outer * cos(angle(i)), c.y + outer * sin(angle(i)))) }
            for i in stride(from: steps, through: 0, by: -1) {
                ring.addLine(to: pt(c.x + inner * cos(angle(i)), c.y + inner * sin(angle(i))))
            }
            ring.closeSubpath()

            let a0 = G.arcStart * .pi / 180
            let tail = Path(ellipseIn: CGRect(
                x: (c.x + G.ringRadius * cos(a0) - G.ringWidth / 2) * s,
                y: (c.y + G.ringRadius * sin(a0) - G.ringWidth / 2) * s,
                width: G.ringWidth * s, height: G.ringWidth * s))

            let a1 = G.arcEnd * .pi / 180
            let ex = c.x + G.ringRadius * cos(a1), ey = c.y + G.ringRadius * sin(a1)
            let tx = -sin(a1), ty = cos(a1)       // clockwise tangent
            let nx = cos(a1), ny = sin(a1)        // outward normal
            let bx = ex - tx * 0.012, by = ey - ty * 0.012
            var head = Path()
            head.move(to: pt(ex + tx * G.headLength, ey + ty * G.headLength))
            head.addLine(to: pt(bx + nx * G.headHalf, by + ny * G.headHalf))
            head.addLine(to: pt(bx - nx * G.headHalf, by - ny * G.headHalf))
            head.closeSubpath()

            let faceRect = CGRect(x: (c.x - G.faceRadius) * s, y: (c.y - G.faceRadius) * s,
                                  width: G.faceRadius * 2 * s, height: G.faceRadius * 2 * s)
            let face = Path(ellipseIn: faceRect)

            var art = ctx
            art.addFilter(.shadow(color: G.shadow.opacity(0.38), radius: 0.018 * s, x: 0, y: 0.018 * s))
            art.drawLayer { layer in
                layer.fill(ring, with: .color(G.cream))
                layer.fill(tail, with: .color(G.cream))
                layer.fill(head, with: .color(G.cream))
                layer.fill(face, with: .linearGradient(
                    Gradient(colors: [G.cream, G.creamMid, G.creamShade]),
                    startPoint: CGPoint(x: faceRect.midX, y: faceRect.minY),
                    endPoint: CGPoint(x: faceRect.midX, y: faceRect.maxY)))
            }

            // Blush
            for side: CGFloat in [-1, 1] {
                var cheek = ctx
                cheek.translateBy(x: (c.x + side * 0.118) * s, y: 0.556 * s)
                cheek.scaleBy(x: 1, y: 0.62)
                let r = 0.042 * s
                cheek.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [G.blush.opacity(0.45), G.blush.opacity(0)]),
                                                 center: .zero, startRadius: 0, endRadius: r))
            }

            // Eyes with catch-lights
            for side: CGFloat in [-1, 1] {
                let x = c.x + side * 0.072, y: CGFloat = 0.495
                let w: CGFloat = 0.046, h: CGFloat = 0.062
                ctx.fill(Path(ellipseIn: CGRect(x: (x - w / 2) * s, y: (y - h / 2) * s, width: w * s, height: h * s)),
                         with: .color(G.ink))
                let hr = w * 0.2
                let hx = x - w * 0.16, hy = y - h * 0.2
                ctx.fill(Path(ellipseIn: CGRect(x: (hx - hr) * s, y: (hy - hr) * s, width: hr * 2 * s, height: hr * 2 * s)),
                         with: .color(.white))
            }

            // Smile
            var smile = Path()
            smile.move(to: pt(c.x - 0.058, 0.575))
            smile.addQuadCurve(to: pt(c.x + 0.058, 0.575), control: pt(c.x, 0.575 + 0.080))
            ctx.stroke(smile, with: .color(G.ink),
                       style: StrokeStyle(lineWidth: max(1, 0.020 * s), lineCap: .round))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.16), radius: size * 0.08, x: 0, y: size * 0.03)
        .accessibilityHidden(true)
    }
}
