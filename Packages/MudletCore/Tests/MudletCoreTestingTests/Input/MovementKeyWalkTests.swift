import MudletCore
import MudletCoreTesting
import Testing

// What a tap on the pad does in the game: Android's GameScreen walk(), which MovementPadTest tries
@MainActor @Suite struct MovementKeyWalkTests {
    let engine = FakeEngine(game: FakeGame())

    init() {
        engine.connectTo(host: "game.example", port: 4000, tls: nil)
    }

    @Test func aKeyWithoutABindingSendsTheMappersWordAsTyped() throws {
        engine.scripts.variables[MapperDirections.configs] = Variables(variables: [
            Variable(key: VariableKey(name: "use_translation", type: .string), type: .boolean, value: "true"),
        ])
        engine.scripts.variables[MapperDirections.langDirs] = Variables(variables: [
            Variable(key: VariableKey(name: "e", type: .string), type: .string, value: "ö"),
        ])
        try MovementKey.east.walk(engine, bindings: [])
        try MovementKey.up.walk(engine, bindings: [])
        #expect(engine.sent == ["ö", "u"])
        #expect(!engine.calls.contains { $0.hasPrefix("pressKey") })
    }

    @Test func aKeyWithABindingOnItsNumberPadKeyPressesIt() throws {
        let eight = KeyBinding(key: 0x38, modifiers: KeyModifier.keypad.bit)
        engine.keyBindings = [eight]
        try MovementKey.north.walk(engine, bindings: [eight])
        #expect(engine.calls.contains("pressKey(56, \(KeyModifier.keypad.bit), 8)"))
        #expect(engine.sent.isEmpty)
    }

    @Test func aBindingGoneSinceTheAppWasToldSendsTheWordInstead() throws {
        // The profile's keyBindings had keypad 8 when the pad read them; a script has since disabled it
        let eight = KeyBinding(key: 0x38, modifiers: KeyModifier.keypad.bit)
        try MovementKey.north.walk(engine, bindings: [eight])
        #expect(engine.calls.contains("pressKey(56, \(KeyModifier.keypad.bit), 8)"))
        #expect(engine.sent == ["n"])
    }

    @Test func theWordGoesThroughTheSendGiven() throws {
        // The app's, which the suggestions and the history learn from too
        var sent: [String] = []
        let eight = KeyBinding(key: 0x38, modifiers: KeyModifier.keypad.bit)
        try MovementKey.north.walk(engine, bindings: [eight]) { sent.append($0) }
        try MovementKey.south.walk(engine, bindings: []) { sent.append($0) }
        #expect(sent == ["n", "s"])
        #expect(engine.sent.isEmpty)
    }
}
