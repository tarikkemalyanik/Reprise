import AppKit
import CoreGraphics

// MARK: - Window anchor

/// The window a mouse button event was aimed at, captured at record time:
/// the owning app and the window's frame in global (top-left origin) points.
/// Playback shifts the event by however far that window has since moved, so
/// clicks land on the same spot of the window instead of the same spot of
/// the screen.
struct WindowAnchor: Codable, Hashable, Sendable {
    /// Bundle identifier, or the process name for apps without one.
    var app: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(app: String, frame: CGRect) {
        self.app = app
        x = frame.minX
        y = frame.minY
        width = frame.width
        height = frame.height
    }

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    var isValid: Bool {
        !app.isEmpty && [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0
    }
}

// MARK: - Display layout

/// The arrangement of displays a macro was recorded on.
struct DisplayLayout: Codable, Equatable, Sendable {
    struct Display: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    var displays: [Display]

    /// Active displays in global top-left coordinates (the space CGEvent uses).
    static func current() -> DisplayLayout {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return DisplayLayout(displays: [])
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else {
            return DisplayLayout(displays: [])
        }
        let displays = ids.prefix(Int(count)).map { id -> Display in
            let b = CGDisplayBounds(id)
            return Display(x: b.minX, y: b.minY, width: b.width, height: b.height)
        }
        return DisplayLayout(displays: displays.sorted { ($0.x, $0.y) < ($1.x, $1.y) })
    }

    /// Union of all displays, or `.null` when there are none.
    var bounds: CGRect {
        displays.reduce(CGRect.null) { $0.union($1.frame) }
    }

    /// Same displays at the same positions and sizes, in any order.
    func matches(_ other: DisplayLayout) -> Bool {
        guard displays.count == other.displays.count else { return false }
        return displays.allSatisfy { d in
            other.displays.contains {
                abs($0.x - d.x) < 1 && abs($0.y - d.y) < 1
                    && abs($0.width - d.width) < 1 && abs($0.height - d.height) < 1
            }
        }
    }

    /// e.g. "2 displays · 1512×982, 2560×1440"
    var summary: String {
        let sizes = displays.map { "\(Int($0.width))×\(Int($0.height))" }.joined(separator: ", ")
        return displays.count == 1 ? sizes : "\(displays.count) displays · \(sizes)"
    }
}

// MARK: - Window lookup

enum WindowLocator {
    struct Window: Equatable {
        let pid: pid_t
        let layer: Int
        let frame: CGRect
        let app: String
    }

    /// Ordinary app windows, floating panels and modal sheets sit below the
    /// Dock's level (20). Menus, the menu bar and the Dock itself are above it
    /// and stay screen-anchored.
    static let anchorableLayers = 0..<20

    private static let ownPID = ProcessInfo.processInfo.processIdentifier
    private static let lock = NSLock()
    private static var appIDs: [pid_t: String] = [:]

    /// Visible windows of other processes, front to back. Bounds and owners
    /// are available without Screen Recording permission. Thread-safe.
    static func onScreenWindows() -> [Window] {
        guard let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        return info.compactMap { entry in
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownPID,
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 1, frame.height > 1 else { return nil }
            if let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha <= 0.01 {
                return nil
            }
            let owner = entry[kCGWindowOwnerName as String] as? String
            return Window(pid: pid, layer: layer, frame: frame,
                          app: appIdentifier(pid: pid, fallback: owner))
        }
    }

    static func appIdentifier(pid: pid_t, fallback: String?) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let cached = appIDs[pid] { return cached }
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            ?? fallback ?? "pid:\(pid)"
        appIDs[pid] = id
        return id
    }

    /// The anchor for a mouse-down at `point` (record time).
    ///
    /// A click into a menu or pop-up that the app opened from a previous
    /// anchored click — a context menu, a pop-up button's list — inherits that
    /// click's window, because the menu moves with the window. Menu-bar menus
    /// open far from the previous click, so they stay screen-anchored.
    static func anchor(at point: CGPoint, in windows: [Window],
                       following previous: (anchor: WindowAnchor, point: CGPoint)?) -> WindowAnchor? {
        guard let hit = windows.first(where: { $0.frame.contains(point) }) else { return nil }
        if anchorableLayers.contains(hit.layer) {
            return WindowAnchor(app: hit.app, frame: hit.frame)
        }
        if let previous, previous.anchor.app == hit.app,
           hit.frame.insetBy(dx: -48, dy: -48).contains(previous.point) {
            return previous.anchor
        }
        return nil
    }
}

// MARK: - Playback

/// Shifts anchored mouse events by how far their window moved since recording.
/// Owned by one playback run and used only on its worker thread.
final class PlaybackWindowAnchoring {
    private let events: [RecordedEvent]
    /// Event index → index of the anchored mouse-down that governs it.
    private let segments: [Int?]
    private let locate: () -> [WindowLocator.Window]
    private let screens: [CGRect]
    private var resolvedSegment: Int?
    private var offset = CGVector.zero

    init(events: [RecordedEvent],
         locate: @escaping () -> [WindowLocator.Window] = WindowLocator.onScreenWindows,
         screens: [CGRect] = DisplayLayout.current().displays.map(\.frame)) {
        self.events = events
        self.segments = Self.segments(for: events)
        self.locate = locate
        self.screens = screens
    }

    /// Forget the cached offset, e.g. at the start of each loop.
    func reset() { resolvedSegment = nil }

    /// `event` moved along with its window. Windows are looked up once per
    /// click (segment), not per event, so long pointer paths stay cheap.
    func adjusted(_ event: RecordedEvent, at index: Int) -> RecordedEvent {
        guard event.kind.isMouse, segments.indices.contains(index),
              let segment = segments[index], let anchor = events[segment].anchor else { return event }
        if resolvedSegment != segment {
            offset = Self.offset(for: anchor, in: locate())
            resolvedSegment = segment
        }
        guard offset != .zero else { return event }
        var moved = event
        moved.x += offset.dx
        moved.y += offset.dy
        // Never push a click off every display; fall back to the recorded spot.
        if !screens.isEmpty, !screens.contains(where: { $0.contains(moved.location) }) { return event }
        return moved
    }

    static func segments(for events: [RecordedEvent]) -> [Int?] {
        var result = [Int?](repeating: nil, count: events.count)
        var active: [Int64: Int] = [:]   // button → anchored mouse-down index
        for (i, e) in events.enumerated() {
            let button = buttonNumber(e)
            switch e.kind {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                if e.anchor != nil {
                    active[button] = i
                    result[i] = i
                } else {
                    active[button] = nil
                }
            case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                if e.anchor != nil { result[i] = active[button] ?? i }
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                let start = active.removeValue(forKey: button)
                if e.anchor != nil { result[i] = start ?? i }
            default:
                break
            }
        }
        // Pointer moves approach the next click, so they follow its window.
        var next: Int?
        for i in events.indices.reversed() {
            switch events[i].kind {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                next = result[i]
            case .mouseMoved:
                result[i] = next
            default:
                break
            }
        }
        return result
    }

    /// Where the anchor's window is now relative to where it was recorded.
    /// Prefers an unmoved window, then one of the same size (the same window,
    /// moved), then the app's frontmost window. No window → no shift.
    static func offset(for anchor: WindowAnchor, in windows: [WindowLocator.Window]) -> CGVector {
        let recorded = anchor.frame
        let candidates = windows.filter {
            $0.app == anchor.app && WindowLocator.anchorableLayers.contains($0.layer)
        }
        func sameSize(_ f: CGRect) -> Bool {
            abs(f.width - recorded.width) < 2 && abs(f.height - recorded.height) < 2
        }
        func samePlace(_ f: CGRect) -> Bool {
            sameSize(f) && abs(f.minX - recorded.minX) < 1 && abs(f.minY - recorded.minY) < 1
        }
        guard let target = candidates.first(where: { samePlace($0.frame) })
                ?? candidates.first(where: { sameSize($0.frame) })
                ?? candidates.first else { return .zero }
        return CGVector(dx: target.frame.minX - recorded.minX, dy: target.frame.minY - recorded.minY)
    }

    private static func buttonNumber(_ e: RecordedEvent) -> Int64 {
        switch e.kind {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged: return 0
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: return 1
        default: return max(2, e.mouseButton)
        }
    }
}
