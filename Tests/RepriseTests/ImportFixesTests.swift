import XCTest
@testable import Reprise

final class ImportFixesTests: XCTestCase {
    /// One 20-byte EVENTMSG journal record (little-endian).
    private func record(_ message: UInt32, _ paramL: UInt32, _ paramH: UInt32, time: UInt32) -> [UInt8] {
        [message, paramL, paramH, time, 0].flatMap { value in
            (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) }
        }
    }

    func testRecMovesWhileButtonHeldBecomeDrags() throws {
        let bytes = record(0x0200, 10, 10, time: 1000)      // move
            + record(0x0201, 10, 10, time: 1010)            // left down
            + record(0x0200, 50, 60, time: 1020)            // move while held
            + record(0x0202, 50, 60, time: 1030)            // left up
            + record(0x0200, 70, 80, time: 1040)            // move after release
            + record(0x0204, 70, 80, time: 1050)            // right down
            + record(0x0200, 90, 95, time: 1060)            // move while right held
        let result = try RecMacroImporter.parse(Data(bytes))
        XCTAssertEqual(result.events.map(\.kind), [
            .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .mouseMoved, .rightMouseDown, .rightMouseDragged,
        ])
        XCTAssertEqual(result.events[6].mouseButton, 1)
    }

    func testMinimalNativeMacroKeepsItsSettings() throws {
        // The README example omits id/modifiedAt; it must still import fully.
        let json = """
        {"name": "Standup", "loops": 3, "speed": 2.0, "tags": ["work"], "createdAt": 766094400,
         "events": [{"kind": 5, "time": 0.0, "x": 1, "y": 2, "keyCode": 0, "flags": 0,
                     "mouseButton": 0, "clickCount": 0, "scrollDeltaY": 0, "scrollDeltaX": 0}]}
        """
        let macro = try JSONDecoder().decode(SavedMacro.self, from: Data(json.utf8))
        XCTAssertEqual(macro.name, "Standup")
        XCTAssertEqual(macro.loops, 3)
        XCTAssertEqual(macro.speed, 2.0)
        XCTAssertEqual(macro.tags, ["work"])
        XCTAssertEqual(macro.modifiedAt, macro.createdAt)
        XCTAssertEqual(macro.events.count, 1)
    }

    func testTextButtonDefaultsToLeftWhenOmittedBeforeSuffixes() throws {
        let result = try TextMacroFormat.parse("""
        REPRISE 1
        DOWN 10 20 +CMD
        UP 10 20 clicks=2
        DOWN 10 20 4
        DOWN 10 20 X
        """)
        XCTAssertEqual(result.events.map(\.kind), [.leftMouseDown, .leftMouseUp, .otherMouseDown])
        XCTAssertEqual(result.events[0].flags, ModFlag.command)
        XCTAssertEqual(result.events[1].clickCount, 2)
        XCTAssertEqual(result.events[2].mouseButton, 4)
        XCTAssertEqual(result.skipped, 1, "an unknown button token is a bad line")
    }

    func testTextExportUsesCanonicalKeyNames() {
        let events: [RecordedEvent] = [
            .make(.keyDown, time: 0, keyCode: 36),
            .make(.keyDown, time: 0.1, keyCode: 53),
            .make(.keyDown, time: 0.2, keyCode: 51),
            .make(.flagsChanged, time: 0.3, keyCode: 55, flags: ModFlag.command),
        ]
        let text = TextMacroFormat.export(events)
        XCTAssertTrue(text.contains("KEYDOWN RETURN"))
        XCTAssertTrue(text.contains("KEYDOWN ESC"))
        XCTAssertTrue(text.contains("KEYDOWN BACKSPACE"))
        XCTAssertTrue(text.contains("FLAGS CMD"))
    }
}
