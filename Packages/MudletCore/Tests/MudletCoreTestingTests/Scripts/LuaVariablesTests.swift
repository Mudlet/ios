import MudletCore
import MudletCoreTesting
import Testing

// The Variables view's rows over the fake engine: Android's VariablesTest and VariablesClient's
@MainActor @Suite struct LuaVariablesTests {
    let engine = FakeEngine()
    let variables: LuaVariables

    private static let gmcp = VariableKey(name: "gmcp", type: .string)
    private static let char = VariableKey(name: "Char", type: .string)

    init() {
        engine.scripts.variables = [
            []: Variables(variables: [
                Variable(key: Self.gmcp, type: .table, members: 1),
                Variable(key: VariableKey(name: "target", type: .string), type: .string, value: "rat"),
                Variable(key: VariableKey(name: "_G", type: .string), type: .table, hidden: true, members: 1),
            ]),
            [Self.gmcp]: Variables(variables: [Variable(key: Self.char, type: .table, members: 1)]),
            [Self.gmcp, Self.char]: Variables(variables: [Variable(key: VariableKey(name: "hp", type: .string), type: .number, value: "300")]),
        ]
        variables = LuaVariables(engine: engine)
    }

    private func names(_ rows: [VariableRow]) -> [String] {
        rows.map { row in
            switch row {
            case .entry(_, let variable, let depth, _): String(repeating: " ", count: depth) + variable.shownName
            case .unread(_, let depth): String(repeating: " ", count: depth) + "?"
            case .more(_, let shown, let total, let depth): String(repeating: " ", count: depth) + "\(shown)/\(total)"
            }
        }
    }

    @Test func theGlobalsAreReadAndATableOpensToItsMembers() {
        #expect(variables.rows().isEmpty, "none until read")
        variables.refresh()
        #expect(names(variables.rows()) == ["gmcp", "target"])
        #expect(variables.levels[[]]?.hiddenLeftOut == 1)
        variables.toggle([Self.gmcp])
        variables.toggle([Self.gmcp, Self.char])
        #expect(names(variables.rows()) == ["gmcp", " Char", "  hp", "target"])
        variables.toggle([Self.gmcp])
        #expect(names(variables.rows()) == ["gmcp", "target"], "closed with what is open in it")
        variables.toggle([Self.gmcp])
        #expect(names(variables.rows()) == ["gmcp", " Char", "  hp", "target"], "which opens with it again")
    }

    @Test func theHiddenOnesShowWhenAskedFor() {
        variables.setShowHidden(true)
        #expect(names(variables.rows()) == ["gmcp", "target", "_G"])
    }

    @Test func aSearchOpensTheTablesThatHaveWhatItFinds() {
        variables.refresh()
        variables.toggle([Self.gmcp])
        variables.toggle([Self.gmcp, Self.char])
        variables.toggle([Self.gmcp])
        #expect(names(variables.rows(query: "HP")) == ["gmcp", " Char", "  hp"])
    }

    @Test func aTableGoneSinceItWasListedClosesAndSaysWhy() {
        variables.refresh()
        engine.scripts.variables[[Self.gmcp]] = nil
        variables.toggle([Self.gmcp])
        #expect(!variables.open.contains([Self.gmcp]))
        #expect(variables.refusal == "no table at that path")
    }

    @Test func aLongTableShowsAPageAtATime() {
        let many = (1...1200).map { Variable(key: VariableKey(name: "\($0)", type: .number), type: .number, value: "0") }
        engine.scripts.variables[[]] = Variables(variables: many)
        variables.refresh()
        #expect(names(variables.rows()).last == "500/1200")
        variables.more([])
        #expect(variables.rows().count == 1001)
        #expect(names(variables.rows()).first == "[1]", "a number key in brackets")
    }

    @Test func aRowWritesWhatTheDesktopsViewDoes() {
        func preview(_ type: VariableType, _ value: String = "", members: Int = 0, indexed: Bool = false) -> VariablePreview {
            Variable(type: type, value: value, members: members, membersIndexed: indexed).preview
        }
        #expect(preview(.string, "  two   words\nmore") == .text("two words"))
        #expect(preview(.string, String(repeating: "a", count: 81)) == .text(String(repeating: "a", count: 80) + "…"))
        #expect(preview(.number, "3.5") == .value("3.5"))
        #expect(preview(.table) == .emptyTable)
        #expect(preview(.table, members: 3, indexed: true) == .items(3))
        #expect(preview(.table, members: 3) == .keys(3))
        #expect(Variable(type: .string, value: "a\nb").rowCuts)
        #expect(!Variable(type: .string, value: "ab").rowCuts)
        #expect(!Variable(key: VariableKey(name: "0x1", type: .table), type: .table, members: 2).opens, "a table as a key names it anew each read")
    }
}
