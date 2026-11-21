import Carbon.HIToolbox
import CoreGraphics
import XCTest
@testable import Reprise

final class HotkeyBindingTests: XCTestCase {
    func testLegacyBindingWithoutModifiersDecodesAsBareKey() throws {
        let json = #"{"keyCode": 97, "name": "F6"}"#.data(using: .utf8)!
        let binding = try JSONDecoder().decode(HotkeyBinding.self, from: json)
        XCTAssertEqual(binding.keyCode, 97)
        XCTAssertEqual(binding.modifiers, 0)
        XCTAssertEqual(binding.name, "F6")
        XCTAssertNil(binding.validationError)
    }

    func testComboRoundTripsThroughJSON() throws {
        let binding = HotkeyBinding(
            keyCode: UInt16(kVK_ANSI_K),
            modifiers: HotkeyChord.carbonControl | HotkeyChord.carbonOption,
            characters: "k"
        )
        let decoded = try JSONDecoder().decode(HotkeyBinding.self, from: JSONEncoder().encode(binding))
        XCTAssertEqual(decoded, binding)
        XCTAssertEqual(decoded.name, "⌃⌥K")
    }

    func testDisplayNameUsesCanonicalModifierOrderAndLayoutCharacter() {
        let all = HotkeyChord.supportedModifiers
        XCTAssertEqual(HotkeyBinding(keyCode: UInt16(kVK_ANSI_1), modifiers: all, characters: "1").name, "⌃⌥⇧⌘1")
        // The label follows the active layout: on Turkish-Q this key types "ı".
        XCTAssertEqual(HotkeyBinding(keyCode: UInt16(kVK_ANSI_I), modifiers: HotkeyChord.carbonCommand,
                                     characters: "ı").name, "⌘I")
        XCTAssertEqual(HotkeyBinding(keyCode: UInt16(kVK_Space), modifiers: HotkeyChord.carbonOption,
                                     characters: " ").name, "⌥Space")
        XCTAssertEqual(HotkeyBinding(keyCode: UInt16(kVK_F5), modifiers: 0, characters: "\u{F708}").name, "F5")
        XCTAssertEqual(HotkeyBinding(keyCode: UInt16(kVK_ANSI_Keypad3), modifiers: HotkeyChord.carbonControl,
                                     characters: "3").name, "⌃Num3")
    }

    func testBareKeysOtherThanFunctionKeysAreRejected() {
        XCTAssertNotNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: 0, characters: "a").validationError)
        XCTAssertNotNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: HotkeyChord.carbonShift,
                                      characters: "a").validationError)
        XCTAssertNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: HotkeyChord.carbonCommand,
                                   characters: "a").validationError)
        XCTAssertNil(HotkeyBinding(keyCode: UInt16(kVK_F5), modifiers: 0, characters: nil).validationError)
        XCTAssertNil(HotkeyBinding(keyCode: UInt16(kVK_F5), modifiers: HotkeyChord.carbonShift,
                                   characters: nil).validationError)
    }

    func testOptionOnlyCombosAreRejectedWhereMacOSRefusesThem() throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("restriction starts with macOS 15") }
        let opt = HotkeyChord.carbonOption, shift = HotkeyChord.carbonShift
        XCTAssertNotNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_1), modifiers: opt, characters: "1").validationError)
        XCTAssertNotNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_K), modifiers: opt | shift, characters: "k").validationError)
        XCTAssertNil(HotkeyBinding(keyCode: UInt16(kVK_ANSI_1), modifiers: opt | HotkeyChord.carbonControl,
                                   characters: "1").validationError)
        XCTAssertNil(HotkeyBinding(keyCode: UInt16(kVK_F5), modifiers: opt, characters: nil).validationError)
    }

    func testModifierKeyAloneIsRejected() {
        XCTAssertNotNil(HotkeyBinding(keyCode: UInt16(kVK_Command), modifiers: HotkeyChord.carbonCommand,
                                      characters: nil).validationError)
    }

    func testConflictIgnoresLabelAndUnsupportedModifierBits() {
        let a = HotkeyBinding(keyCode: 97, modifiers: HotkeyChord.carbonCommand, name: "⌘F6")
        let b = HotkeyBinding(keyCode: 97, modifiers: HotkeyChord.carbonCommand | UInt32(alphaLock), name: "other")
        let c = HotkeyBinding(keyCode: 97, modifiers: 0, name: "F6")
        XCTAssertTrue(a.conflicts(with: b))
        XCTAssertFalse(a.conflicts(with: c))
    }

    func testCarbonModifiersIgnoreFnAndCapsLock() {
        XCTAssertEqual(HotkeyChord.carbonModifiers(from: [.maskSecondaryFn, .maskAlphaShift, .maskNumericPad]), 0)
        XCTAssertEqual(HotkeyChord.carbonModifiers(from: [.maskCommand, .maskShift]),
                       HotkeyChord.carbonCommand | HotkeyChord.carbonShift)
    }
}
