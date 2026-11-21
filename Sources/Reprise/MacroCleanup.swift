import CoreGraphics
import Foundation

/// One-click tidying for raw recordings: drop redundant pointer moves and
/// shorten long idle pauses. Pure functions on an event list, so the editor
/// can apply them as a single undoable edit.
enum MacroCleanup {
    struct Options: Equatable {
        var thinMouseMoves = true
        /// A move is kept only if the pointer travelled at least this far…
        var minMoveDistance: CGFloat = 4
        /// …and at least this long after the previous kept move.
        var minMoveInterval: TimeInterval = 1.0 / 60.0
        /// Pauses longer than this are shortened; nil leaves timing alone.
        var pauseThreshold: TimeInterval? = 2.0
        /// What a shortened pause becomes.
        var pauseTarget: TimeInterval = 0.5
    }

    struct Report: Equatable {
        var removedMoves = 0
        var shortenedPauses = 0
        var timeSaved: TimeInterval = 0

        var isEmpty: Bool { removedMoves == 0 && shortenedPauses == 0 }

        var summary: String {
            var parts: [String] = []
            if removedMoves > 0 {
                parts.append("removed \(removedMoves) mouse move\(removedMoves == 1 ? "" : "s")")
            }
            if shortenedPauses > 0 {
                parts.append("shortened \(shortenedPauses) pause\(shortenedPauses == 1 ? "" : "s") "
                    + "(−\(String(format: "%.1f", timeSaved)) s)")
            }
            guard !parts.isEmpty else { return "Already tidy — nothing to change." }
            let text = parts.joined(separator: ", ") + "."
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    static func tidy(_ events: [RecordedEvent], options: Options = Options()) -> (events: [RecordedEvent], report: Report) {
        var report = Report()
        var result = options.thinMouseMoves ? thinMoves(events, options, &report) : events
        if let threshold = options.pauseThreshold, threshold > 0 {
            result = compressPauses(result, threshold: threshold,
                                    target: max(0, min(options.pauseTarget, threshold)), &report)
        }
        return (result, report)
    }

    /// Keeps the last move of every run (so the pointer still arrives exactly
    /// where the next click or hover expects it) and otherwise only moves that
    /// are both far enough and late enough after the previous kept one.
    private static func thinMoves(_ events: [RecordedEvent], _ o: Options, _ report: inout Report) -> [RecordedEvent] {
        var kept: [RecordedEvent] = []
        kept.reserveCapacity(events.count)
        var lastPoint: CGPoint?
        var lastMoveTime = -Double.infinity
        for (i, e) in events.enumerated() {
            guard e.kind == .mouseMoved else {
                kept.append(e)
                if e.kind.isMouse { lastPoint = e.location }
                continue
            }
            let lastOfRun = i + 1 >= events.count || events[i + 1].kind != .mouseMoved
            let far = lastPoint.map { hypot(e.x - $0.x, e.y - $0.y) >= o.minMoveDistance } ?? true
            let spaced = e.time - lastMoveTime >= o.minMoveInterval
            if lastOfRun || (far && spaced) {
                kept.append(e)
                lastPoint = e.location
                lastMoveTime = e.time
            } else {
                report.removedMoves += 1
            }
        }
        return kept
    }

    /// Shortens every gap longer than `threshold` (including the delay before
    /// the first event) to `target`. Gaps while a mouse button is held are left
    /// alone, so long-press and press-and-hold interactions keep working.
    private static func compressPauses(_ events: [RecordedEvent], threshold: TimeInterval,
                                       target: TimeInterval, _ report: inout Report) -> [RecordedEvent] {
        var out = events
        var shift: TimeInterval = 0
        var previous: TimeInterval = 0
        var buttonsDown = Set<Int64>()
        for i in out.indices {
            let original = out[i].time
            let gap = original - previous
            if gap > threshold, buttonsDown.isEmpty {
                shift += gap - target
                report.shortenedPauses += 1
            }
            out[i].time = max(0, original - shift)
            previous = original
            switch out[i].kind {
            case .leftMouseDown: buttonsDown.insert(0)
            case .rightMouseDown: buttonsDown.insert(1)
            case .otherMouseDown: buttonsDown.insert(max(2, out[i].mouseButton))
            case .leftMouseUp: buttonsDown.remove(0)
            case .rightMouseUp: buttonsDown.remove(1)
            case .otherMouseUp: buttonsDown.remove(max(2, out[i].mouseButton))
            default: break
            }
        }
        report.timeSaved = shift
        return out
    }
}
