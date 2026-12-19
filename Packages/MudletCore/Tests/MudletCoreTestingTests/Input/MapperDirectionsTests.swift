@testable import MudletCore
import MudletCoreTesting
import Testing

// The movement pad's words, read from the generic mapper's `map.configs` at each tap as its speedwalk would send them:
// Android's MapperDirectionsTest
@MainActor @Suite struct MapperDirectionsTests {
    let engine = FakeEngine(game: FakeGame())

    private func string(_ name: String, _ value: String) -> Variable {
        Variable(key: VariableKey(name: name, type: .string), type: .string, value: value)
    }

    // Hidden, so that a read without the hidden ones would not see them
    private func translating(_ on: Bool) -> Variables {
        Variables(variables: [
            Variable(key: VariableKey(name: "lang_dirs", type: .string), type: .table, hidden: true, members: 44),
            Variable(key: VariableKey(name: "use_translation", type: .string), type: .boolean, value: "\(on)", hidden: true),
        ])
    }

    private var swedish: Variables {
        Variables(variables: [string("e", "ö"), string("n", "n"), string("d", "ner"), string("out", "ut"), string("east", "öster")])
    }

    private func mapper(configs: Variables?, langDirs: Variables?) {
        engine.scripts.variables[MapperDirections.configs] = configs
        engine.scripts.variables[MapperDirections.langDirs] = langDirs
    }

    private func tap(_ way: String) -> String { MapperDirections.word(way, engine: engine) }

    @Test func aTapSendsTheMappersWordForItsWayWhileItTranslates() {
        mapper(configs: translating(true), langDirs: swedish)
        #expect(tap("e") == "ö")
    }

    @Test func withTranslationOffTheWayItselfIsSentAsTheMappersSpeedwalkSendsIt() {
        mapper(configs: translating(false), langDirs: swedish)
        #expect(tap("e") == "e")
    }

    @Test func withoutTheGenericMapperTheWayItselfIsSent() {
        mapper(configs: nil, langDirs: nil)
        #expect(tap("out") == "out")
    }

    @Test func aLangDirsTheEngineDoesNotListUnderConfigsSendsTheWayItself() {
        // The table map.defaults holds too, listed under that name alone
        mapper(configs: translating(true), langDirs: nil)
        #expect(tap("d") == "d")
    }

    @Test func aWordThatIsNoStringWithTextInItSendsTheWayItself() {
        let configs = translating(true).variables
        let number = Variable(key: VariableKey(name: "n", type: .string), type: .number, value: "1")
        #expect(MapperDirections.word("n", configs: configs, langDirs: [number]) == "n")
        #expect(MapperDirections.word("n", configs: configs, langDirs: [string("n", "  ")]) == "n")
        let numberKey = Variable(key: VariableKey(name: "n", type: .number), type: .string, value: "x")
        #expect(MapperDirections.word("n", configs: configs, langDirs: [numberKey]) == "n", "a number key is another key")
        #expect(MapperDirections.word("in", configs: configs, langDirs: swedish.variables) == "in", "a way it has no word for")
        #expect(MapperDirections.word("out", configs: configs, langDirs: swedish.variables) == "ut")
        #expect(MapperDirections.word("e", configs: Array(configs.prefix(1)), langDirs: swedish.variables) == "e", "no use_translation")
        #expect(MapperDirections.word("e", configs: [string("use_translation", "true")], langDirs: swedish.variables) == "e", "a use_translation that is no boolean")
    }

    @Test func eachTapReadsTheWordsAfresh() {
        mapper(configs: translating(true), langDirs: swedish)
        #expect(["e", "out", "n"].map(tap) == ["ö", "ut", "n"])
        mapper(configs: translating(false), langDirs: swedish)
        #expect(tap("e") == "e")
    }
}
