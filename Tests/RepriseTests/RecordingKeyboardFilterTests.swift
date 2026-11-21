import Carbon.HIToolbox
import CoreGraphics
import XCTest
@testable import Reprise

final class RecordingKeyboardFilterTests: XCTestCase {
    func testControlKeyDoesNotSuppressConcurrentOrdinaryInput() {
        var filter = RecordingKeyboardFilter()
        filter.ignoredHotkeys = [bare(KeyCode.f6), bare(KeyCode.f7), bare(KeyCode.f8)]
        filter.reset(heldKeys: [])

        XCTAssertTrue(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(KeyCode.f6),
                                          appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_A),
                                           appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_A),
                                           appIsActive: false, keyIsDown: false))
        XCTAssertFalse(filter.shouldIgnore(type: .mouseMoved, keyCode: 0,
                                           appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(KeyCode.f6),
                                          appIsActive: false, keyIsDown: false))
    }

    func testNativeRecordCommandReleasesAreExcludedAfterCaptureStarts() {
        var filter = RecordingKeyboardFilter()
        filter.reset(heldKeys: [UInt16(kVK_ANSI_R), UInt16(kVK_Command)])

        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_R),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_R),
                                           appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                           appIsActive: false, keyIsDown: true))
    }

    func testAppShortcutReleasesRemainExcludedAfterFocusChanges() {
        var filter = RecordingKeyboardFilter()
        filter.reset(heldKeys: [])
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                          appIsActive: true, keyIsDown: true))
        XCTAssertTrue(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_P),
                                          appIsActive: true, keyIsDown: true))
        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_P),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                          appIsActive: false, keyIsDown: false))
    }

    func testOrdinaryCommandShortcutInAnotherAppIsRecorded() {
        var filter = RecordingKeyboardFilter()
        filter.reset(heldKeys: [])
        XCTAssertFalse(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                           appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_R),
                                           appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_R),
                                           appIsActive: false, keyIsDown: false))
        XCTAssertFalse(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                           appIsActive: false, keyIsDown: false))
    }

    func testHeldFnControlHotkeyReleaseIsExcluded() {
        var filter = RecordingKeyboardFilter()
        filter.ignoredHotkeys = [bare(KeyCode.f6)]
        filter.reset(heldKeys: [UInt16(KeyCode.f6), UInt16(kVK_Function)])
        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(KeyCode.f6),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Function),
                                          appIsActive: false, keyIsDown: false))
    }

    func testNewRecordingClearsSuppressionFromPreviousCapture() {
        var filter = RecordingKeyboardFilter()
        filter.reset(heldKeys: [UInt16(kVK_ANSI_R), UInt16(kVK_Command)])
        filter.reset(heldKeys: [])
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_R),
                                           appIsActive: false, keyIsDown: true))
    }

    func testComboShortcutIsExcludedButItsBareKeyIsRecorded() {
        var filter = RecordingKeyboardFilter()
        let controlOption = HotkeyChord.carbonControl | HotkeyChord.carbonOption
        filter.ignoredHotkeys = [HotkeyChord(keyCode: UInt16(kVK_ANSI_K), modifiers: controlOption)]
        filter.reset(heldKeys: [])

        // Typing a plain K (or ⇧K) during the recording must stay in the macro.
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_K),
                                           appIsActive: false, keyIsDown: true))
        XCTAssertFalse(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_K),
                                           appIsActive: false, keyIsDown: false))
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_K),
                                           appIsActive: false, keyIsDown: true, flags: .maskShift))
        XCTAssertFalse(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_K),
                                           appIsActive: false, keyIsDown: false, flags: .maskShift))

        // The exact chord is excluded, and so is its release even after the
        // modifiers were let go first.
        XCTAssertTrue(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(kVK_ANSI_K),
                                          appIsActive: false, keyIsDown: true,
                                          flags: [.maskControl, .maskAlternate]))
        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_K),
                                          appIsActive: false, keyIsDown: false))
    }

    func testFnFlagDoesNotPreventMatchingAnFKeyShortcut() {
        var filter = RecordingKeyboardFilter()
        filter.ignoredHotkeys = [bare(KeyCode.f6)]
        filter.reset(heldKeys: [])
        // Laptop F-keys carry the secondary-Fn flag; Carbon ignores it, so must we.
        XCTAssertTrue(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(KeyCode.f6),
                                          appIsActive: false, keyIsDown: true, flags: .maskSecondaryFn))
        // Release it: a key still held after an excluded press stays suppressed.
        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(KeyCode.f6),
                                          appIsActive: false, keyIsDown: false))
        // ⌘F6 is a different chord and is recorded.
        XCTAssertFalse(filter.shouldIgnore(type: .keyDown, keyCode: UInt16(KeyCode.f6),
                                           appIsActive: false, keyIsDown: true, flags: .maskCommand))
    }

    func testHeldComboModifiersAreExcludedWhenCaptureStarts() {
        var filter = RecordingKeyboardFilter()
        let commandShift = HotkeyChord.carbonCommand | HotkeyChord.carbonShift
        filter.ignoredHotkeys = [HotkeyChord(keyCode: UInt16(kVK_ANSI_1), modifiers: commandShift)]
        filter.reset(heldKeys: [UInt16(kVK_ANSI_1), UInt16(kVK_Command), UInt16(kVK_Shift)])

        XCTAssertTrue(filter.shouldIgnore(type: .keyUp, keyCode: UInt16(kVK_ANSI_1),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Command),
                                          appIsActive: false, keyIsDown: false))
        XCTAssertTrue(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Shift),
                                          appIsActive: false, keyIsDown: false))
        // Later, ordinary Shift use is recorded again.
        XCTAssertFalse(filter.shouldIgnore(type: .flagsChanged, keyCode: UInt16(kVK_Shift),
                                           appIsActive: false, keyIsDown: true))
    }

    private func bare(_ keyCode: UInt32) -> HotkeyChord {
        HotkeyChord(keyCode: UInt16(keyCode), modifiers: 0)
    }
}
