import MudletCore
import SwiftUI
import Testing

@testable import Mudlet

/// The keys a field's own handling leaves to the game screen's key commands
struct KeysAboveTests {
    private static func bound(_ bindings: KeyBinding...) -> KeysAbove {
        KeysAbove(commands: BoundKeyCommand.all(Set(bindings)))
    }

    @Test func aBoundKeyIsLeftWithItsOwnModifiersAlone() {
        let above = Self.bound(
            KeyBinding(key: QtKeys.up), KeyBinding(key: 0x41, modifiers: KeyModifier.meta.bit),
            KeyBinding(key: QtKeys.escape))
        #expect(above.take(.upArrow, typing: "\u{F700}", held: []))
        #expect(!above.take(.upArrow, typing: "\u{F700}", held: .shift))
        #expect(!above.take(.downArrow, typing: "\u{F701}", held: []))
        #expect(above.take("a", typing: "a", held: .command))
        #expect(!above.take("a", typing: "a", held: []))
        #expect(above.take(.escape, typing: "\u{1B}", held: []))
    }

    @Test func aLetterWithShiftIsItsKeyAndAnotherCharacterWhatItTypes() {
        let shift = KeyModifier.shift.bit
        let above = Self.bound(KeyBinding(key: 0x42, modifiers: shift), KeyBinding(key: 0x2B, modifiers: shift))
        #expect(above.take("b", typing: "B", held: .shift))
        #expect(!above.take("b", typing: "b", held: []))
        #expect(above.take("=", typing: "+", held: .shift))
        #expect(!above.take("=", typing: "=", held: []))
    }

    @Test func aNumberPadsBindingLeavesTheKeyElsewhere() {
        let above = Self.bound(KeyBinding(key: 0x2B, modifiers: KeyModifier.keypad.bit))
        #expect(!above.take("+", typing: "+", held: []))
    }

    @Test func theCaretKeyIsLeftWithOptionToo() {
        let tab = KeysAbove(caretKey: .tab)
        #expect(tab.take(.tab, typing: "\t", held: []))
        #expect(tab.take(.tab, typing: "\t", held: .alt))
        for held: HardwareKeys.Held in [.shift, .control, .command] {
            #expect(!tab.take(.tab, typing: "\t", held: held))
        }
        let control = KeysAbove(caretKey: .ctrlTab)
        #expect(control.take(.tab, typing: "\t", held: .control))
        #expect(!control.take(.tab, typing: "\t", held: []))
        #expect(!KeysAbove(caretKey: .f6).take(.tab, typing: "\t", held: []))
    }
}
