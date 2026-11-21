import XCTest
@testable import Reprise

final class WindowAnchoringTests: XCTestCase {
    private let safariFrame = CGRect(x: 100, y: 100, width: 800, height: 600)
    private var safari: WindowAnchor { WindowAnchor(app: "com.apple.Safari", frame: safariFrame) }

    private func window(_ app: String, _ frame: CGRect, layer: Int = 0) -> WindowLocator.Window {
        WindowLocator.Window(pid: 1, layer: layer, frame: frame, app: app)
    }

    func testClickAnchorsToFrontmostWindowUnderPointer() {
        let windows = [
            window("com.apple.Notes", CGRect(x: 0, y: 0, width: 300, height: 300)),
            window("com.apple.Safari", safariFrame),
        ]
        XCTAssertEqual(WindowLocator.anchor(at: CGPoint(x: 400, y: 400), in: windows, following: nil), safari)
        XCTAssertEqual(WindowLocator.anchor(at: CGPoint(x: 150, y: 150), in: windows, following: nil)?.app,
                       "com.apple.Notes", "front-to-back order wins where windows overlap")
        XCTAssertNil(WindowLocator.anchor(at: CGPoint(x: 2000, y: 2000), in: windows, following: nil))
    }

    func testMenuBarAndDockStayScreenAnchored() {
        let windows = [window("com.apple.dock", CGRect(x: 0, y: 1000, width: 1440, height: 80), layer: 20)]
        XCTAssertNil(WindowLocator.anchor(at: CGPoint(x: 500, y: 1040), in: windows, following: nil))
    }

    func testContextMenuInheritsTheWindowThatOpenedIt() {
        let menu = window("com.apple.Safari", CGRect(x: 405, y: 405, width: 200, height: 300), layer: 101)
        let previous = (anchor: safari, point: CGPoint(x: 400, y: 400))
        XCTAssertEqual(WindowLocator.anchor(at: CGPoint(x: 450, y: 500), in: [menu], following: previous), safari)

        // A menu-bar menu opens far from the last click and is not inherited.
        let menuBarMenu = window("com.apple.Safari", CGRect(x: 1000, y: 25, width: 200, height: 300), layer: 101)
        XCTAssertNil(WindowLocator.anchor(at: CGPoint(x: 1050, y: 100), in: [menuBarMenu], following: previous))
    }

    func testOffsetFollowsMovedWindowAndPrefersUnmovedOne() {
        let moved = window("com.apple.Safari", safariFrame.offsetBy(dx: 50, dy: -20))
        XCTAssertEqual(PlaybackWindowAnchoring.offset(for: safari, in: [moved]), CGVector(dx: 50, dy: -20))

        let unmoved = window("com.apple.Safari", safariFrame)
        XCTAssertEqual(PlaybackWindowAnchoring.offset(for: safari, in: [moved, unmoved]), .zero)

        XCTAssertEqual(PlaybackWindowAnchoring.offset(for: safari, in: []), .zero, "no window → no shift")
    }

    func testMovesFollowTheClickTheyLeadTo() {
        var down = RecordedEvent.make(.leftMouseDown, time: 0.2, x: 400, y: 400)
        var up = RecordedEvent.make(.leftMouseUp, time: 0.3, x: 400, y: 400)
        down.anchor = safari
        up.anchor = safari
        let events = [
            RecordedEvent.make(.mouseMoved, time: 0, x: 300, y: 300),
            RecordedEvent.make(.mouseMoved, time: 0.1, x: 390, y: 395),
            down, up,
            RecordedEvent.make(.mouseMoved, time: 0.5, x: 10, y: 10),   // after the last click
        ]
        XCTAssertEqual(PlaybackWindowAnchoring.segments(for: events), [2, 2, 2, 2, nil])

        let moved = window("com.apple.Safari", safariFrame.offsetBy(dx: 50, dy: 20))
        let anchoring = PlaybackWindowAnchoring(events: events, locate: { [moved] },
                                                screens: [CGRect(x: 0, y: 0, width: 1440, height: 900)])
        XCTAssertEqual(anchoring.adjusted(events[0], at: 0).location, CGPoint(x: 350, y: 320))
        XCTAssertEqual(anchoring.adjusted(events[2], at: 2).location, CGPoint(x: 450, y: 420))
        XCTAssertEqual(anchoring.adjusted(events[4], at: 4).location, CGPoint(x: 10, y: 10))
    }

    func testShiftNeverPushesAClickOffScreen() {
        var down = RecordedEvent.make(.leftMouseDown, time: 0, x: 1400, y: 400)
        down.anchor = safari
        let moved = window("com.apple.Safari", safariFrame.offsetBy(dx: 500, dy: 0))
        let anchoring = PlaybackWindowAnchoring(events: [down], locate: { [moved] },
                                                screens: [CGRect(x: 0, y: 0, width: 1440, height: 900)])
        XCTAssertEqual(anchoring.adjusted(down, at: 0).location, down.location)
    }

    func testDisplayLayoutMatchIgnoresOrder() {
        let a = DisplayLayout(displays: [.init(x: 0, y: 0, width: 1512, height: 982),
                                         .init(x: 1512, y: 0, width: 2560, height: 1440)])
        let b = DisplayLayout(displays: Array(a.displays.reversed()))
        let c = DisplayLayout(displays: [.init(x: 0, y: 0, width: 1512, height: 982)])
        XCTAssertTrue(a.matches(b))
        XCTAssertFalse(a.matches(c))
        XCTAssertEqual(a.bounds, CGRect(x: 0, y: 0, width: 4072, height: 1440))
    }

    func testAnchorsSurviveJSONAndInvalidOnesAreDropped() throws {
        var event = RecordedEvent.make(.leftMouseDown, time: 0, x: 1, y: 2)
        event.anchor = safari
        let decoded = try JSONDecoder().decode(RecordedEvent.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(decoded.anchor, safari)

        event.anchor = WindowAnchor(app: "x", frame: CGRect(x: 0, y: 0, width: 0, height: 10))
        XCTAssertNil(RecordedEvent.normalized([event])[0].anchor)
    }
}
