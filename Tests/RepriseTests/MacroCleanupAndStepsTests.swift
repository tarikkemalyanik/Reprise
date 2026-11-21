import XCTest
@testable import Reprise

final class MacroCleanupTests: XCTestCase {
    func testThinningKeepsTheLastMoveBeforeAClick() {
        var events: [RecordedEvent] = (0..<50).map {
            .make(.mouseMoved, time: Double($0) * 0.004, x: CGFloat($0), y: 0)   // 250 Hz, 1 pt apart
        }
        events.append(.make(.leftMouseDown, time: 0.3, x: 49, y: 0))
        let (tidied, report) = MacroCleanup.tidy(events, options: .init(pauseThreshold: nil))

        XCTAssertGreaterThan(report.removedMoves, 30)
        XCTAssertEqual(tidied.count, events.count - report.removedMoves)
        let lastMove = tidied.last(where: { $0.kind == .mouseMoved })
        XCTAssertEqual(lastMove?.x, 49, "the pointer still arrives exactly where it clicks")
        XCTAssertEqual(tidied.last?.kind, .leftMouseDown)
    }

    func testLongPausesAreShortenedButNotWhileAButtonIsHeld() {
        let events: [RecordedEvent] = [
            .make(.keyDown, time: 5.0, keyCode: 0),          // 5 s initial delay
            .make(.keyUp, time: 5.1, keyCode: 0),
            .make(.leftMouseDown, time: 9.1, x: 1, y: 1),    // 4 s pause
            .make(.leftMouseUp, time: 12.1, x: 1, y: 1),     // 3 s long-press: kept
        ]
        let (tidied, report) = MacroCleanup.tidy(events, options: .init(thinMouseMoves: false,
                                                                        pauseThreshold: 2, pauseTarget: 0.5))
        XCTAssertEqual(report.shortenedPauses, 2)
        assertTimes(tidied.map(\.time), [0.5, 0.6, 1.1, 4.1])
        XCTAssertEqual(report.timeSaved, 8.0, accuracy: 1e-9)
        XCTAssertTrue(report.summary.hasPrefix("Shortened 2 pauses"))
    }

    func testNothingToDoSaysSo() {
        let events: [RecordedEvent] = [.make(.keyDown, time: 0.1, keyCode: 0)]
        let (_, report) = MacroCleanup.tidy(events)
        XCTAssertTrue(report.isEmpty)
        XCTAssertEqual(report.summary, "Already tidy — nothing to change.")
    }
}

final class MacroStepBuilderTests: XCTestCase {
    /// A US-ish layout stub so tests don't depend on the machine's keyboard.
    private var builder: MacroStepBuilder {
        var b = MacroStepBuilder()
        b.appName = { $0 == "com.apple.Safari" ? "Safari" : $0 }
        b.character = { code, shift, _ in
            let map: [UInt16: String] = [4: "h", 14: "e", 37: "l", 31: "o", 49: " ", 8: "c"]
            return map[code].map { shift ? $0.uppercased() : $0 }
        }
        return b
    }

    func testPointerPathIsItsOwnStepBeforeTheClick() {
        var down = RecordedEvent.make(.leftMouseDown, time: 0.2, x: 412, y: 188, clickCount: 1)
        down.anchor = WindowAnchor(app: "com.apple.Safari", frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let events: [RecordedEvent] = [
            .make(.mouseMoved, time: 0, x: 300, y: 100),
            .make(.mouseMoved, time: 0.1, x: 410, y: 186),
            down,
            .make(.leftMouseUp, time: 0.25, x: 412, y: 188, clickCount: 1),
        ]
        let steps = builder.steps(from: events)
        XCTAssertEqual(steps.map(\.kind), [.move, .click])
        XCTAssertEqual(steps[0].detail, "to (410, 186)")
        XCTAssertEqual(steps[0].indices, [0, 1])
        XCTAssertEqual(steps[1].title, "Click in Safari")
        XCTAssertEqual(steps[1].detail, "at (412, 188)")
        XCTAssertEqual(steps[1].indices, [2, 3])
    }

    func testDoubleClickMergesAndDragIsRecognised() {
        let events: [RecordedEvent] = [
            .make(.leftMouseDown, time: 0, x: 10, y: 10, clickCount: 1),
            .make(.leftMouseUp, time: 0.05, x: 10, y: 10, clickCount: 1),
            .make(.leftMouseDown, time: 0.1, x: 10, y: 10, clickCount: 2),
            .make(.leftMouseUp, time: 0.15, x: 10, y: 10, clickCount: 2),
            .make(.leftMouseDown, time: 0.3, x: 100, y: 100, clickCount: 1),
            .make(.leftMouseDragged, time: 0.35, x: 150, y: 120),
            .make(.leftMouseUp, time: 0.4, x: 200, y: 140, clickCount: 1),
        ]
        let steps = builder.steps(from: events)
        XCTAssertEqual(steps.map(\.kind), [.doubleClick, .drag])
        XCTAssertEqual(steps[0].title, "Double-click")
        XCTAssertEqual(steps[1].detail, "(100, 100) → (200, 140)")
    }

    func testTypingShortcutsAndWaits() {
        func key(_ code: UInt16, _ t: Double, flags: UInt64 = 0) -> [RecordedEvent] {
            [.make(.keyDown, time: t, keyCode: code, flags: flags),
             .make(.keyUp, time: t + 0.02, keyCode: code, flags: flags)]
        }
        var events: [RecordedEvent] = []
        events += [.make(.flagsChanged, time: 0, keyCode: 56, flags: ModFlag.shift)]
        events += key(4, 0.05, flags: ModFlag.shift)                       // H
        events += [.make(.flagsChanged, time: 0.08, keyCode: 56, flags: 0)]
        events += key(14, 0.1) + key(37, 0.2) + key(37, 0.3) + key(31, 0.4)
        events += key(8, 2.5, flags: ModFlag.command)                     // ⌘C after a pause
        events += key(125, 2.7) + key(125, 2.8)                            // ↓ ↓

        let steps = builder.steps(from: events)
        XCTAssertEqual(steps.map(\.kind), [.type, .wait, .shortcut, .key])
        XCTAssertEqual(steps[0].title, "Type “Hello”")
        XCTAssertEqual(steps[2].title, "Press ⌘C")
        XCTAssertEqual(steps[3].title, "Press ↓ ×2")
        XCTAssertTrue(steps[0].indices.contains(0), "the Shift press belongs to the typing step")
        // Every event is owned by exactly one step.
        XCTAssertEqual(steps.flatMap(\.indices).sorted(), Array(events.indices))
    }
}

final class StepEditingTests: XCTestCase {
    private var builder: MacroStepBuilder {
        var b = MacroStepBuilder()
        b.character = { _, _, _ in nil }
        return b
    }

    func testModifierReleaseBelongsToTheShortcutItEnds() {
        // ⌘⇥ followed by releasing ⌘ (the trailing row in the screenshot).
        let events: [RecordedEvent] = [
            .make(.flagsChanged, time: 0, keyCode: 55, flags: ModFlag.command),
            .make(.keyDown, time: 0.1, keyCode: 48, flags: ModFlag.command),
            .make(.keyUp, time: 0.15, keyCode: 48, flags: ModFlag.command),
            .make(.flagsChanged, time: 0.3, keyCode: 55, flags: 0),
        ]
        let steps = builder.steps(from: events)
        XCTAssertEqual(steps.map(\.kind), [.shortcut])
        XCTAssertEqual(steps[0].title, "Press ⌘⇥")
        XCTAssertEqual(steps[0].indices, [0, 1, 2, 3])
    }

    func testRemovingAWaitPullsLaterEventsForward() {
        let recorder = Recorder()
        recorder.loadEvents([
            .make(.keyDown, time: 0.1, keyCode: 0), .make(.keyUp, time: 0.2, keyCode: 0),
            .make(.keyDown, time: 3.2, keyCode: 1), .make(.keyUp, time: 3.3, keyCode: 1),
        ])
        recorder.removePause(from: 0.2, to: 3.2)
        assertTimes(recorder.events.map(\.time), [0.1, 0.2, 0.25, 0.35])
        XCTAssertEqual(recorder.events.map(\.keyCode), [0, 0, 1, 1])
    }

    func testRemovingPointerMovesKeepsClicksAndDrags() {
        let recorder = Recorder()
        recorder.loadEvents([
            .make(.mouseMoved, time: 0, x: 1, y: 1),
            .make(.leftMouseDown, time: 0.1, x: 5, y: 5),
            .make(.leftMouseDragged, time: 0.2, x: 9, y: 9),
            .make(.leftMouseUp, time: 0.3, x: 9, y: 9),
            .make(.mouseMoved, time: 0.4, x: 20, y: 20),
        ])
        XCTAssertEqual(recorder.removeMouseMoves(), 2)
        XCTAssertEqual(recorder.events.map(\.kind), [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
    }
}

private func assertTimes(_ a: [Double], _ b: [Double], accuracy: Double = 1e-9,
                         file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}
