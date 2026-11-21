import SwiftUI

/// A thumbnail of where a macro clicks: the recorded displays as outlines,
/// clicks as dots (green left, amber right/other) and drags as violet paths.
/// Lets you tell macros apart at a glance without reading their names.
struct ClickMapView: View {
    let layout: DisplayLayout
    private let clicks: [(point: CGPoint, primary: Bool)]
    private let drags: [[CGPoint]]

    private static let maxClicks = 400
    private static let maxDrags = 40
    private static let maxPointsPerDrag = 60

    init(events: [RecordedEvent], layout: DisplayLayout) {
        self.layout = layout
        var clicks: [(point: CGPoint, primary: Bool)] = []
        var drags: [[CGPoint]] = []
        var currentDrag: [CGPoint] = []
        var lastDown: CGPoint?
        for e in events {
            switch e.kind {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                if clicks.count < Self.maxClicks { clicks.append((e.location, e.kind == .leftMouseDown)) }
                lastDown = e.location
                currentDrag = []
            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                if currentDrag.isEmpty, let lastDown { currentDrag.append(lastDown) }
                currentDrag.append(e.location)
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                if currentDrag.count > 1, drags.count < Self.maxDrags {
                    drags.append(Self.sampled(currentDrag + [e.location]))
                }
                currentDrag = []
            default:
                break
            }
        }
        self.clicks = clicks
        self.drags = drags
    }

    var body: some View {
        Canvas { ctx, size in
            let world = worldBounds
            guard world.width > 0, world.height > 0 else { return }
            let scale = min(size.width / world.width, size.height / world.height)
            let ox = (size.width - world.width * scale) / 2
            let oy = (size.height - world.height * scale) / 2
            func map(_ p: CGPoint) -> CGPoint {
                CGPoint(x: ox + (p.x - world.minX) * scale, y: oy + (p.y - world.minY) * scale)
            }

            for display in layout.displays {
                let origin = map(display.frame.origin)
                let rect = CGRect(x: origin.x, y: origin.y,
                                  width: display.width * scale, height: display.height * scale)
                let shape = Path(roundedRect: rect, cornerRadius: 2, style: .continuous)
                ctx.fill(shape, with: .color(.primary.opacity(0.07)))
                ctx.stroke(shape, with: .color(.primary.opacity(0.18)), lineWidth: 0.5)
            }
            for path in drags {
                var line = Path()
                line.addLines(path.map(map))
                ctx.stroke(line, with: .color(Brand.sigViolet.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
            for click in clicks {
                let c = map(click.point)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.6, y: c.y - 1.6, width: 3.2, height: 3.2)),
                         with: .color(click.primary ? Brand.sigGreen : Brand.sigAmber))
            }
        }
        .accessibilityHidden(true)
    }

    /// The recorded displays, or the clicked area when no layout is known.
    private var worldBounds: CGRect {
        let screens = layout.bounds
        if !screens.isNull, screens.width > 0, screens.height > 0 { return screens }
        let points = clicks.map(\.point) + drags.flatMap { $0 }
        guard let first = points.first else { return CGRect(x: 0, y: 0, width: 1440, height: 900) }
        let box = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        return box.insetBy(dx: -max(40, box.width * 0.1), dy: -max(40, box.height * 0.1))
    }

    private static func sampled(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > maxPointsPerDrag else { return points }
        let step = Double(points.count - 1) / Double(maxPointsPerDrag - 1)
        return (0..<maxPointsPerDrag).map { points[Int((Double($0) * step).rounded())] }
    }
}
