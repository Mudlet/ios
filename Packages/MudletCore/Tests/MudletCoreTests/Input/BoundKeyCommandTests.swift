import Testing

@testable import MudletCore

// A bound key as a key command names it: the way back from HardwareKeys.of, which names the key the player pressed
@Suite struct BoundKeyCommandTests {
    private typealias Usage = HardwareKeys.Usage
    private let keypad = KeyModifier.keypad.bit

    private func command(_ usage: Int, _ held: HardwareKeys.Held = [], _ shifted: String = "") -> BoundKeyCommand? {
        HardwareKeys.of(usage: usage, held: held, shifted: shifted).flatMap(BoundKeyCommand.of)
    }

    @Test func aBoundKeyIsTheKeyThatWasPressed() {
        let pressed: [(Int, HardwareKeys.Held, String)] = [
            (Usage.f1, [], ""), (Usage.f12, [.control, .alt], ""), (Usage.upArrow, [.shift], ""),
            (Usage.escape, [], ""), (Usage.pageDown, [.command], ""), (Usage.deleteForward, [], ""),
            (Usage.tab, [], "\t"), (Usage.tab, [.shift], "\t"), (Usage.returnKey, [.alt], "\r"),
            (Usage.a, [], "a"), (Usage.a, [.shift], "A"), (Usage.a, [.control, .command], "a"),
            (Usage.one, [.shift], "!"), (Usage.keypad8, [], "8"), (Usage.keypadPlus, [.control], "+"),
            (Usage.keypadEnter, [], "\r"), (Usage.space, [], " "),
        ]
        for (usage, held, shifted) in pressed {
            let key = HardwareKeys.of(usage: usage, held: held, shifted: shifted)
            let named = key.flatMap(BoundKeyCommand.of)
            #expect(named?.binding == key, "usage \(usage)")
            #expect(named?.held == held, "usage \(usage)")
        }
    }

    @Test func theInputIsWhatAKeyCommandMatches() {
        #expect(command(Usage.f1 + 5)?.input == .function(6))
        #expect(command(Usage.upArrow)?.input == .upArrow)
        #expect(command(Usage.deleteForward)?.input == .deleteForward)
        #expect(command(Usage.a, [.shift], "A")?.input == .character("a"), "a letter in lower case, with Shift held")
        #expect(command(Usage.one, [.shift], "!")?.input == .character("!"), "a sign as Shift types it")
        #expect(command(Usage.tab, [.shift], "\t")?.input == .character("\t"), "Qt's Backtab is Shift and Tab")
        #expect(command(Usage.a, [], "é")?.input == .character("é"))
    }

    @Test func aNumberPadKeyIsTheNumberPadsAlone() {
        let eight = command(Usage.keypad8, [], "8")
        #expect(eight?.input == .character("8"))
        #expect(eight?.keypad == true)
        #expect(command(Usage.keypadEnter)?.input == .character("\r"))
        #expect(command(Usage.keypadEnter)?.keypad == true)
        #expect(command(Usage.one, [], "1")?.keypad == false)
        #expect(BoundKeyCommand.of(KeyBinding(key: QtKeys.up, modifiers: keypad)) == nil, "Num Lock off, never on iOS")
    }

    @Test func theTextIsWhatTheKeyTypes() {
        #expect(command(Usage.a, [], "a")?.text == "a")
        #expect(command(Usage.a, [.shift], "A")?.text == "A")
        #expect(command(Usage.one, [.shift], "!")?.text == "!")
        #expect(command(Usage.keypad8, [], "8")?.text == "8", "as the movement pad's press gives it")
        #expect(command(Usage.space, [], " ")?.text == " ")
        #expect(command(Usage.a, [.control], "a")?.text == "", "Control types nothing")
        #expect(command(Usage.a, [.alt], "a")?.text == "")
        #expect(command(Usage.f1)?.text == "")
    }

    @Test func aKeyNoKeyCommandNamesIsLeftOut() {
        #expect(command(Usage.insert) == nil)
        #expect(command(Usage.pause) == nil)
        #expect(BoundKeyCommand.of(KeyBinding(key: QtKeys.f1 + 12, modifiers: 0)) == nil, "F13")
        #expect(BoundKeyCommand.of(KeyBinding(key: 0x0100_0020, modifiers: 0)) == nil, "Shift alone")
    }

    @Test func aMainWindowShortcutBeatsABindingOnItsKey() {
        let meta = KeyModifier.meta.bit
        let reconnect = KeyBinding(key: 0x52, modifiers: meta)
        let historyKey = KeyBinding(key: 0x52, modifiers: KeyModifier.control.bit)
        let f1 = KeyBinding(key: QtKeys.f1, modifiers: 0)
        let games = KeyBinding(key: 0x43, modifiers: meta | KeyModifier.alt.bit)
        let bound = BoundKeyCommand.all([reconnect, historyKey, f1, games]).map(\.binding)
        #expect(bound == [historyKey, f1], "Command+R reconnects, Option+Command+C is the games")
    }

    @Test func aShortcutsKeyAsABindingNamesIt() {
        #expect(GameShortcuts.binding(.history) == KeyBinding(key: 0x52, modifiers: KeyModifier.control.bit))
        #expect(GameShortcuts.binding(.search) == KeyBinding(key: 0x46, modifiers: KeyModifier.meta.bit))
        let help = KeyBinding(key: 0x48, modifiers: KeyModifier.shift.bit | KeyModifier.meta.bit)
        #expect(GameShortcuts.binding(.help) == help)
        #expect(BoundKeyCommand.all([help]).map(\.binding) == [help], "a binding on Help's key is the binding's")
        let findRoom = KeyBinding(key: 0x46, modifiers: KeyModifier.meta.bit | KeyModifier.alt.bit)
        #expect(GameShortcuts.binding(.findRoom) == findRoom)
        #expect(BoundKeyCommand.all([findRoom]).map(\.binding) == [findRoom], "and one on the room search's")
        #expect(GameShortcuts.binding(.complete) == nil, "Tab")
    }
}
