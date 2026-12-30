import MudletCore
import SwiftUI
import Testing

@testable import Mudlet

/// The keys a field's own handling leaves to the game screen's key commands
struct KeysAboveTests {
    private struct Above {
        var bindings: Set<KeyBinding> = []
        var caretKey = CaretKey.none

        func take(_ key: KeyEquivalent, typing typed: String, held: EventModifiers) -> Bool {
            KeysAbove.takes(
                key, typing: typed, modifiers: held, commands: BoundKeyCommand.all(bindings), caretKey: caretKey)
        }
    }

    private static func bound(_ bindings: KeyBinding...) -> Above { Above(bindings: Set(bindings)) }

    @Test func aBoundKeyIsLeftWithItsOwnModifiersAlone() {
        let above = Self.bound(
            KeyBinding(key: QtKeys.up), KeyBinding(key: 0x41, modifiers: KeyModifier.meta.bit),
            KeyBinding(key: QtKeys.escape))
        // As UIKit gives an arrow, and without
        #expect(above.take(.upArrow, typing: "\u{F700}", held: .numericPad))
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
        // On no key: the 1 with Shift types "!"
        #expect(!Self.bound(KeyBinding(key: 0x31, modifiers: shift)).take("1", typing: "!", held: .shift))
        // A German keyboard's
        #expect(Self.bound(KeyBinding(key: 0x3F, modifiers: shift)).take("ß", typing: "?", held: .shift))
    }

    @Test func aNumberPadsKeyAndTheSameKeyElsewhereAreTwo() {
        let pad = KeyModifier.keypad.bit
        let above = Self.bound(
            KeyBinding(key: 0x2B, modifiers: pad), KeyBinding(key: 0x38), KeyBinding(key: QtKeys.enter, modifiers: pad))
        #expect(above.take("+", typing: "+", held: .numericPad))
        #expect(!above.take("+", typing: "+", held: []))
        #expect(above.take("8", typing: "8", held: []))
        #expect(!above.take("8", typing: "8", held: .numericPad))
        #expect(above.take(KeyEquivalent("\u{3}"), typing: "\u{3}", held: .numericPad))
        #expect(!above.take(.return, typing: "\r", held: []))
    }

    @Test(arguments: [
        (KeyEquivalent.pageUp, QtKeys.pageUp), (.pageDown, QtKeys.pageDown), (.home, QtKeys.home), (.end, QtKeys.end),
        (.upArrow, QtKeys.up), (.downArrow, QtKeys.down), (.leftArrow, QtKeys.left), (.rightArrow, QtKeys.right),
        (.deleteForward, QtKeys.delete), (.escape, QtKeys.escape),
    ])
    func aKeyWithANameIsLeft(key: KeyEquivalent, bound: Int) {
        #expect(Self.bound(KeyBinding(key: bound)).take(key, typing: String(key.character), held: []))
        #expect(!Self.bound(KeyBinding(key: QtKeys.tab)).take(key, typing: String(key.character), held: []))
    }

    @Test func theCaretKeyIsLeftWithOptionToo() {
        let tab = Above(caretKey: .tab)
        #expect(tab.take(.tab, typing: "\t", held: []))
        #expect(tab.take(.tab, typing: "\t", held: .option))
        for held: EventModifiers in [.shift, .control, .command] {
            #expect(!tab.take(.tab, typing: "\t", held: held))
        }
        let control = Above(caretKey: .ctrlTab)
        #expect(control.take(.tab, typing: "\t", held: .control))
        #expect(!control.take(.tab, typing: "\t", held: []))
        #expect(!Above(caretKey: .f6).take(.tab, typing: "\t", held: []))
    }
}
