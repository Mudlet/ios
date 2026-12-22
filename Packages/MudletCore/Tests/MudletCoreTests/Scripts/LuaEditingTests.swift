import Foundation
import Testing

@testable import MudletCore

// The Lua field's edits, which need no screen: Android's LuaEditingTest
@Suite struct LuaEditingTests {
    // The text with | where the cursor is
    private func edit(_ marked: String) -> LuaEdit {
        let at = marked.firstIndex(of: "|")!
        return LuaEdit(marked.replacingOccurrences(of: "|", with: ""), cursor: marked.utf16.distance(from: marked.startIndex, to: at))
    }

    private func marked(_ edit: LuaEdit) -> String {
        let units = Array(edit.text.utf16)
        return String(decoding: units[..<edit.cursor], as: UTF16.self) + "|" + String(decoding: units[edit.cursor...], as: UTF16.self)
    }

    /// What the editor shows once Enter is typed at the | of before
    private func enter(_ before: String) -> String {
        let at = edit(before)
        return marked(LuaEditing.autoIndent(before: at.text, after: LuaEditing.insert("\n", in: at.text, from: at.cursor, to: at.cursor)))
    }

    @Test func aNewLineStartsWhereTheLineAboveDoes() {
        #expect(enter("  local a = 1|") == "  local a = 1\n  |")
        #expect(enter("a|") == "a\n|")
        #expect(enter("\tx()|\nend") == "\tx()\n\t|\nend")
    }

    @Test func aLineThatOpensABlockIndentsTheNext() {
        #expect(enter("if hp < 300 then|") == "if hp < 300 then\n  |")
        #expect(enter("  for i = 1, 3 do -- thrice|") == "  for i = 1, 3 do -- thrice\n    |")
        #expect(enter("else|") == "else\n  |")
        #expect(enter("local function count(mob)|") == "local function count(mob)\n  |")
        #expect(enter("kills = {|") == "kills = {\n  |")
        #expect(enter("cecho(|") == "cecho(\n  |")
        #expect(enter("undo|") == "undo\n|", "not a block: the word is inside a name")
        #expect(enter("send(\"hi\")|") == "send(\"hi\")\n|", "nor a call that is closed")
    }

    @Test func onlyATypedNewLineIsIndented() {
        let pasted = LuaEdit("  a\nb", cursor: 5)
        #expect(LuaEditing.autoIndent(before: "  a", after: pasted) == pasted, "a paste with a line break in it")
        let typed = LuaEdit("  ab", cursor: 4)
        #expect(LuaEditing.autoIndent(before: "  a", after: typed) == typed)
        let deleted = LuaEdit("  a", cursor: 3)
        #expect(LuaEditing.autoIndent(before: "  a\n", after: deleted) == deleted)
    }

    @Test func aNewLineBeforeAnotherIsIndentedByTheLineItEnds() {
        #expect(enter("if x then|\nend") == "if x then\n  |\nend")
        #expect(enter("  a|\n\nb") == "  a\n  |\n\nb")
        #expect(enter("  a\n|\nb") == "  a\n\n|\nb", "an empty line has nothing to carry on")
        #expect(enter("  a\n|b") == "  a\n\n|b", "nor has the start of a line")
    }

    @Test func anInsertReplacesWhatIsSelected() {
        #expect(marked(LuaEditing.insert("(", in: "abc", from: 1, to: 2)) == "a(|c")
        #expect(marked(LuaEditing.insert("(", in: "abc", from: 2, to: 1)) == "a(|c", "the selection's ends either way round")
        #expect(marked(LuaEditing.insert("..", in: "abc", from: 9, to: 9)) == "abc..|")
        #expect(marked(LuaEditing.insert("x", in: "é😀", from: 3, to: 3)) == "é😀x|", "positions count UTF-16 units")
    }

    /// What the editor shows once snippet is typed at the | of before
    private func type(_ before: String, _ snippet: String) -> String {
        let at = edit(before)
        return marked(LuaEditing.insertSnippet(snippet, in: at.text, from: at.cursor, to: at.cursor))
    }

    @Test func aSnippetLeavesTheCursorAtItsMark() {
        #expect(type("|", "send(\"|\")") == "send(\"|\")")
        #expect(type("x = |", "matches[2]") == "x = matches[2]|", "with no mark, after it")
        #expect(type("|", "a(|b|)") == "a(|b|)", "only the first mark")
        #expect(marked(LuaEditing.insertSnippet("f(|)", in: "local x = 1", from: 6, to: 7)) == "local f(|) = 1", "over what is selected")
    }

    @Test func aSnippetsLinesStartAsDeepAsTheLineItIsTypedOn() {
        #expect(type("  hp()\n  |", "if | then\n  \nend") == "  hp()\n  if | then\n    \n  end")
        #expect(type("\tx = |", "f(function()\n  |\nend)") == "\tx = f(function()\n\t  |\n\tend)")
        #expect(type("|", "for i = 1, | do\n  \nend") == "for i = 1, | do\n  \nend", "on the first line, none")
    }

    @Test func theNameAtTheCursorIsWhatIsCompleted() {
        #expect(LuaEditing.completionPrefix("  sel", cursor: 5) == "sel")
        #expect(LuaEditing.completionPrefix("x = gmcp.Char", cursor: 13) == "gmcp.Char")
        #expect(LuaEditing.completionPrefix("db:fe", cursor: 5) == "db:fe")
        #expect(LuaEditing.completionPrefix("s", cursor: 1) == nil, "too short")
        #expect(LuaEditing.completionPrefix("x = 300", cursor: 7) == nil, "a number")
        #expect(LuaEditing.completionPrefix("selectString", cursor: 3) == nil, "the name goes on past the cursor")
        #expect(LuaEditing.completionPrefix("abc", cursor: 7) == nil)
    }

    private let functions = LuaEditing.functions(
        json: Data(
            #"{"mudletCommit": "x", "functions": {"selectString": "selectString(text, n)", "send": "send(command, [echo])", "Send": "", "setBold": "setBold([window], bool)", "echo": "echo(text)"}}"#
                .utf8))

    @Test func theFunctionListIsReadByName() {
        #expect(functions.map(\.name) == ["echo", "selectString", "send", "Send", "setBold"])
        #expect(functions.first { $0.name == "send" }?.signature == "send(command, [echo])")
        #expect(LuaEditing.functions(json: Data("not json".utf8)).isEmpty)
        #expect(LuaEditing.functions(json: Data(#"{"send": "send(command)"}"#.utf8)).isEmpty, "a list of another shape")
    }

    @Test func completionsStartWithWhatWasTypedAsTypedFirst() {
        #expect(LuaEditing.completions("se", functions: functions).map(\.name) == ["selectString", "send", "setBold", "Send"])
        #expect(LuaEditing.completions("sen", functions: functions).map(\.name) == ["send", "Send"])
        #expect(LuaEditing.completions("send", functions: functions).map(\.name) == ["Send"], "a name typed in full is not offered again")
        #expect(LuaEditing.completions("zz", functions: functions).isEmpty)
        let many = (1...20).map { LuaFunction("get\($0)", signature: "") }
        #expect(LuaEditing.completions("ge", functions: many).count == LuaEditing.completionMax)
    }

    @Test func aCompletionReplacesWhatWasTypedOfTheName() {
        let selectString = functions.first { $0.name == "selectString" }!
        #expect(marked(LuaEditing.complete("  sel\nend", cursor: 5, with: selectString)) == "  selectString(|\nend")
    }

    @Test func aLineIsFoundByItsNumber() {
        let text = "one\ntwo\n\nfour"
        #expect(LuaEditing.lineStart(text, line: 1) == 0)
        #expect(LuaEditing.lineStart(text, line: 2) == 4)
        #expect(LuaEditing.lineStart(text, line: 3) == 8)
        #expect(LuaEditing.lineStart(text, line: 4) == 9)
        #expect(LuaEditing.lineStart(text, line: 9) == 9, "a line past the last is the last")
        #expect(LuaEditing.lineStart(text, line: 0) == 0)
        #expect(LuaEditing.lineCount(text) == 4)
        #expect(LuaEditing.lineCount("") == 1)
        #expect(LuaEditing.line(text, at: 0) == 1)
        #expect(LuaEditing.line(text, at: 9) == 4)
    }

    @Test func indentMovesEachLineSelectedAStepDeeper() {
        func indented(_ text: String, _ from: Int, _ to: Int) -> String {
            let deeper = LuaEditing.indent(text, from: from, to: to)
            var units = Array(deeper.text.utf16)
            units.insert(UInt16(UInt8(ascii: "]")), at: deeper.selected.upperBound)
            units.insert(UInt16(UInt8(ascii: "[")), at: deeper.selected.lowerBound)
            return String(decoding: units, as: UTF16.self)
        }
        #expect(indented("a\nb\nc", 0, 3) == "[  a\n  b]\nc")
        #expect(indented("abc\nb", 1, 5) == "  a[bc\n  b]", "from the middle of a line")
        #expect(indented("a\nb\nc", 0, 2) == "[  a\n]b\nc", "none of the line the selection only reaches")
        #expect(indented("a\nb\nc", 3, 0) == "[  a\n  b]\nc", "whichever end comes first")
        #expect(indented("a\rb\rc", 4, 5) == "a\rb\r[  c]", "a \\r alone ends a line")
        #expect(indented("ab", 1, 1) == "a  []b", "with nothing selected, where the cursor is")
    }

    @Test func eachLineBreakBecomesANewLineAlone() {
        let mixed = "a\rb\r\nc\n\rd\n\ne"
        #expect(LuaEditing.plainBreaks(LuaEdit(mixed, cursor: 0)) == LuaEdit("a\nb\nc\nd\n\ne", cursor: 0))
        for (cursor, plain) in [(1, 1), (2, 2), (3, 3), (4, 3), (5, 4), (8, 6), (12, 10)] {
            #expect(LuaEditing.plainBreaks(LuaEdit(mixed, cursor: cursor)).cursor == plain, "\(cursor)")
        }
        let alone = LuaEdit("a\nb", cursor: 2)
        #expect(LuaEditing.plainBreaks(alone) == alone)
    }

    @Test func returnAddsALineWhateverBreaksAreBesideIt() {
        func returned(_ text: String, _ from: Int, _ to: Int) -> String {
            marked(LuaEditing.pressReturn(in: text, from: from, to: to))
        }
        #expect(returned("ab", 1, 1) == "a\n|b")
        #expect(returned("a\rb", 2, 2) == "a\n\n|b")
        #expect(returned("a\r\nb", 1, 1) == "a\n|\nb")
        #expect(returned("a\n\rb", 2, 2) == "a\n|\nb", "between the two of one break")
        #expect(returned("a\rx\nb", 2, 3) == "a\n\n|\nb", "the selection was all that kept the two breaks apart")
        #expect(returned("a\nx\rb", 3, 2) == "a\n\n|\nb", "whichever end comes first")
        #expect(returned("a\r\nb", 0, 4) == "\n|")
        #expect(returned("  if a then\rb", 11, 11) == "  if a then\n    |\nb", "as deep as the line opens")
    }

    @Test func aReturnAfterANewLineEndsNoLineOfItsOwn() {
        func ends(_ text: String) -> [Int] {
            (0..<text.utf16.count).filter { LuaEditing.returnEndsNoLine(text as NSString, at: $0) }
        }
        #expect(ends("a\n\rb") == [2])
        #expect(ends("a\r\n\rb\r\nc\rd").isEmpty, "each \\r here starts a break")
        #expect(ends("a\n\n\r\n\rb") == [3, 5])
    }

    @Test func aLineEndsWhereLuaCountsOne() {
        #expect(LuaEditing.lineCount("a\rb\r\nc\u{2028}d\u{2029}e\nf") == 4)
        #expect(LuaEditing.lineCount("") == 1)
        #expect(LuaEditing.lineCount("a\n\rb\n\r\nc\r\n\rd\n\ne\r\rf") == 10)
        #expect(LuaEditing.lineStart("a\n\rb", line: 2) == 3)
        #expect(LuaEditing.lineStart("a\rb\r\nc", line: 3) == 5)
        #expect(LuaEditing.lineStart("a\rb", line: 9) == 2)
        #expect(LuaEditing.lineStart("a\nb", line: 0) == 0)
    }
}
