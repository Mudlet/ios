import Testing

@testable import MudletCore

// A hardware key as Qt names it for the profile's key bindings: Android's HardwareKeysTest, from the HID usages and
// modifier flags UIKit's UIKey gives in place of Android's key codes and meta state
@Suite struct HardwareKeysTests {
    private let shift = KeyModifier.shift.bit
    private let keypad = KeyModifier.keypad.bit
    private typealias Usage = HardwareKeys.Usage

    private func key(_ usage: Int, _ held: HardwareKeys.Held = [], _ shifted: String = "", numLock: Bool = true) -> KeyBinding? {
        HardwareKeys.of(usage: usage, held: held, shifted: shifted, numLock: numLock)
    }

    @Test func aKeypadDigitIsTheDigitWithNumLockAndTheKeyUnderItWithout() {
        #expect(key(Usage.keypad8, [], "8") == KeyBinding(key: 0x38, modifiers: keypad), "mudlet.keymodifier.Keypad, 8")
        #expect(key(Usage.keypad8, numLock: false) == KeyBinding(key: QtKeys.up, modifiers: keypad))
        #expect(key(Usage.keypad5, numLock: false) == KeyBinding(key: 0x0100_000b, modifiers: keypad), "Clear")
        #expect(key(Usage.keypadPeriod, numLock: false) == KeyBinding(key: QtKeys.delete, modifiers: keypad))
        #expect(key(Usage.keypadPeriod, [], ".") == KeyBinding(key: 0x2E, modifiers: keypad))
        #expect(key(Usage.keypadPlus, [], "+") == KeyBinding(key: 0x2B, modifiers: keypad))
        #expect(key(Usage.keypadEnter) == KeyBinding(key: QtKeys.enter, modifiers: keypad), "Enter, not Return")
        #expect(key(Usage.keypad0, [], "0") == KeyBinding(key: 0x30, modifiers: keypad))
    }

    @Test func functionKeysAndModifiers() {
        #expect(key(Usage.f1) == KeyBinding(key: QtKeys.f1, modifiers: 0))
        #expect(key(Usage.f12, [.control, .alt]) == KeyBinding(key: 0x0100_003b, modifiers: KeyModifier.control.bit | KeyModifier.alt.bit))
        #expect(key(Usage.f1, [.command, .shift]) == KeyBinding(key: QtKeys.f1, modifiers: KeyModifier.meta.bit | shift))
    }

    @Test func f13ToF24AreQtsF13ToF24() {
        // HID usages 0x68 to 0x73, on a Mac's and a PC's extended keyboards; Qt::Key_F13 is 0x0100003c
        #expect(key(0x68) == KeyBinding(key: 0x0100_003c, modifiers: 0))
        #expect(key(0x68, [], "\u{F710}") == KeyBinding(key: 0x0100_003c, modifiers: 0), "as a Mac gives its character")
        #expect(key(0x73, [.shift]) == KeyBinding(key: 0x0100_0047, modifiers: shift), "F24")
    }

    @Test func scrollLockHelpAndMenuAreQtsKeys() {
        #expect(key(0x47) == KeyBinding(key: 0x0100_0026, modifiers: 0), "Scroll Lock")
        #expect(key(0x75) == KeyBinding(key: 0x0100_0058, modifiers: 0), "Help")
        #expect(key(0x65) == KeyBinding(key: 0x0100_0055, modifiers: 0), "a PC's Application key is Qt's Menu")
        #expect(key(0x76) == KeyBinding(key: 0x0100_0055, modifiers: 0), "Menu")
    }

    @Test func theKeypadsDecimalKeyIsWhatItTypes() {
        // A German or French layout's keypad types a comma there, which Qt names Key_Comma with the keypad bit
        #expect(key(Usage.keypadPeriod, [], ",") == KeyBinding(key: 0x2C, modifiers: keypad))
        #expect(key(Usage.keypadPeriod) == KeyBinding(key: 0x2E, modifiers: keypad), "a point where it says nothing")
        // Brazil's ABNT2 keypad has both, the other way round
        #expect(key(Usage.keypadComma, [], ".") == KeyBinding(key: 0x2E, modifiers: keypad))
        #expect(key(Usage.keypadComma) == KeyBinding(key: 0x2C, modifiers: keypad), "a comma where it says nothing")
    }

    @Test func aFunctionKeysCharacterIsNoCharacterKey() {
        // AppKit's function-key characters, U+F700 to U+F7FF, which a Mac gives for the keys no character is typed by
        #expect(key(0x53, [], "\u{F739}") == nil, "Clear, a Mac's Num Lock")
        #expect(!HardwareKeys.typesFromCaret([], "\u{F710}"))
        #expect(HardwareKeys.typesFromCaret([.shift], "\u{F8FF}"), "the Apple logo, Shift+Option+K, types")
    }

    @Test func aPrintableKeyIsTheCharacterItTypesUpperCased() {
        #expect(key(Usage.a, [], "a") == KeyBinding(key: 0x41, modifiers: 0))
        #expect(key(Usage.a, [.shift], "A") == KeyBinding(key: 0x41, modifiers: shift))
        #expect(key(Usage.one, [.shift], "!") == KeyBinding(key: 0x21, modifiers: shift), "Shift+1 is Qt's Exclam")
        #expect(key(Usage.a, [.control], "a") == KeyBinding(key: 0x41, modifiers: KeyModifier.control.bit))
        #expect(key(Usage.space, [], " ") == KeyBinding(key: QtKeys.space, modifiers: 0))
        #expect(key(Usage.a, [], "é") == KeyBinding(key: 0xC9, modifiers: 0), "upper-cased as Qt does")
    }

    @Test func namedKeys() {
        #expect(key(Usage.returnKey, [], "\r") == KeyBinding(key: QtKeys.return, modifiers: 0))
        #expect(key(Usage.escape) == KeyBinding(key: QtKeys.escape, modifiers: 0))
        #expect(key(Usage.tab, [], "\t") == KeyBinding(key: QtKeys.tab, modifiers: 0))
        #expect(key(Usage.tab, [.shift], "\t") == KeyBinding(key: 0x0100_0002, modifiers: shift), "Shift+Tab is Qt's Backtab")
        #expect(key(Usage.upArrow) == KeyBinding(key: QtKeys.up, modifiers: 0))
        #expect(key(Usage.pageDown) == KeyBinding(key: QtKeys.pageDown, modifiers: 0))
        #expect(key(Usage.deleteForward) == KeyBinding(key: QtKeys.delete, modifiers: 0))
        #expect(key(Usage.backspace) == KeyBinding(key: QtKeys.backspace, modifiers: 0))
    }

    @Test func aModifierAloneIsNoKey() {
        #expect(key(Usage.leftShift, [.shift]) == nil)
        #expect(key(Usage.leftShift, [.shift], "") == nil)
    }

    @Test func theCaretKeyIsDesktopsTabWithoutCtrlCtrlTabOrF6Alone() {
        let tab = key(Usage.tab, [], "\t")
        let altTab = key(Usage.tab, [.alt], "\t")
        let ctrlTab = key(Usage.tab, [.control], "\t")
        let shiftTab = key(Usage.tab, [.shift], "\t")
        let f6 = key(Usage.f1 + 5)
        let shiftF6 = key(Usage.f1 + 5, [.shift])
        let f5 = key(Usage.f1 + 4)
        for binding in [tab, ctrlTab, f6, nil] { #expect(!HardwareKeys.caretKeyMatches(.none, binding)) }
        #expect(HardwareKeys.caretKeyMatches(.tab, tab))
        #expect(HardwareKeys.caretKeyMatches(.tab, altTab), "Alt does not stop it")
        #expect(!HardwareKeys.caretKeyMatches(.tab, ctrlTab))
        #expect(!HardwareKeys.caretKeyMatches(.tab, shiftTab), "Backtab")
        #expect(HardwareKeys.caretKeyMatches(.ctrlTab, ctrlTab))
        #expect(!HardwareKeys.caretKeyMatches(.ctrlTab, tab))
        #expect(HardwareKeys.caretKeyMatches(.f6, f6))
        #expect(!HardwareKeys.caretKeyMatches(.f6, shiftF6))
        #expect(!HardwareKeys.caretKeyMatches(.f6, f5))
    }

    @Test func theCaretPassesOverTheLinesAScriptDeleted() {
        let deleted: Set = [0, 3, 4, 7]
        let hidden = { (i: Int) in deleted.contains(i) }
        #expect(HardwareKeys.caretStop(from: 5, to: 4, last: 7, hidden: hidden) == 2, "up over two")
        #expect(HardwareKeys.caretStop(from: 2, to: 3, last: 7, hidden: hidden) == 5, "down over two")
        #expect(HardwareKeys.caretStop(from: 7, to: 7, last: 7, hidden: hidden) == 6, "the last deleted: the one above it")
        #expect(HardwareKeys.caretStop(from: 2, to: 12, last: 7, hidden: hidden) == 6, "a page down past the end")
        #expect(HardwareKeys.caretStop(from: 5, to: 0, last: 7, hidden: hidden) == 1, "to the first, deleted")
        #expect(HardwareKeys.caretStop(from: 1, to: 0, last: 7, hidden: hidden) == 1, "up from the first drawn: it stays")
        #expect(HardwareKeys.caretStop(from: 2, to: 1, last: 7) { _ in false } == 1)
        #expect(HardwareKeys.caretStop(from: 0, to: 1, last: -1) { _ in false } == 0, "a console with no lines yet")
    }

    @Test func theCaretsKeysMoveALineAPageOrToEitherEnd() {
        func to(_ step: HardwareKeys.CaretStep, _ held: HardwareKeys.Held = []) -> Int? {
            HardwareKeys.caretTarget(step, held: held, from: 10, page: 4, last: 20)
        }
        #expect(to(.up) == 9)
        #expect(to(.down) == 11)
        #expect(to(.up, [.shift]) == 9, "Shift does not stop it")
        #expect(to(.pageUp) == 6)
        #expect(to(.pageDown) == 14)
        #expect(to(.home, [.control]) == 0, "Android's Ctrl+Home")
        #expect(to(.end, [.control]) == 20)
        #expect(to(.up, [.command]) == 0, "a Mac's Command+Up")
        #expect(to(.down, [.command]) == 20)
        #expect(to(.home) == nil, "Home alone does not move it, as on Android")
        #expect(to(.end) == nil)
        #expect(HardwareKeys.caretTarget(.pageDown, held: [], from: 3, page: 0, last: 9) == 4, "a page is a line at least")
        #expect(HardwareKeys.caretTarget(.up, held: [], from: 0, page: 4, last: 9) == 0, "up from the first: it stays")
        #expect(HardwareKeys.caretTarget(.pageDown, held: [], from: 8, page: 4, last: 9) == 9, "a page past the end")
    }

    @Test func aPrintableKeyWithoutCtrlAltOrCommandGoesFromTheCaretToTheInputLine() {
        #expect(HardwareKeys.typesFromCaret([], "n"))
        #expect(HardwareKeys.typesFromCaret([.shift], "N"))
        #expect(!HardwareKeys.typesFromCaret([.alt], "n"))
        #expect(!HardwareKeys.typesFromCaret([.control], "n"))
        #expect(!HardwareKeys.typesFromCaret([.command], "n"))
        #expect(!HardwareKeys.typesFromCaret([], "\t"), "Tab")
        #expect(!HardwareKeys.typesFromCaret([], ""), "an arrow key")
    }

    @Test func enterOrTheKeypadsEnterOpensTheCaretsLineMenuAsAndroidsCentreOrEnter() {
        #expect(HardwareKeys.opensCaretLineMenu([], "\r"))
        #expect(HardwareKeys.opensCaretLineMenu([], "\u{3}"), "the keypad's Enter")
        #expect(HardwareKeys.opensCaretLineMenu([.shift], "\r"))
        #expect(!HardwareKeys.opensCaretLineMenu([.command], "\r"), "Command+Return is the system's")
        #expect(!HardwareKeys.opensCaretLineMenu([], "\t"))
        #expect(!HardwareKeys.opensCaretLineMenu([], "n"))
    }
}
