import MudletCore
import SwiftUI

/// An item's Lua, last on its page (Android's LuaField): monospaced and not corrected, a new line indented as the one
/// above it and a step deeper under one that opens a block, and over the keyboard what Lua types most and Mudlet's
/// functions as a name is typed. Nothing is checked as it is typed: what Apply's check found shows above it, with a
/// button that goes to its line, until the code changes.
struct LuaField: View {
    @Binding var code: String
    let problem: LuaProblem?
    @State private var selection: TextSelection?
    /// The text and cursor as last seen together, for where a new line went in
    @State private var seen: LuaEdit?
    @FocusState private var focused: Bool

    /// Mudlet's functions, from its lua-function-list.json as Android's assets have it
    private static let functions: [LuaFunction] = {
        guard let url = Bundle.main.url(forResource: "LuaFunctions", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return [] }
        return LuaEditing.functions(json: data)
    }()

    private static let snippets = [
        "if | then\n  \nend", "for i = 1, | do\n  \nend", "function(|)\n  \nend", "matches[|]", "send(\"|\")",
        "echo(\"|\\n\")", "~=", "..", "--",
    ]

    var body: some View {
        Section {
            if let problem {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        problem.line > 0
                            ? LocalizedStringResource.scriptsLuaProblemAt(problem.line, problem.message)
                            : .scriptsLuaProblem(problem.message)
                    )
                    .foregroundStyle(.red)
                    if problem.line > 0 {
                        Button {
                            go(toLine: problem.line)
                        } label: {
                            Text(.scriptsLuaGoToLine(problem.line))
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }
            TextEditor(text: $code, selection: $selection)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(minHeight: 160)
                .focused($focused)
                .accessibilityLabel(Text(.scriptsLua))
                .onChange(of: code) { before, after in
                    indent(before: before, after: after)
                }
                .onChange(of: selection) {
                    seen = cursor.map { LuaEdit(code, cursor: $0) }
                }
                .toolbar {
                    if focused {
                        ToolbarItemGroup(placement: .keyboard) {
                            keyboardBar
                        }
                    }
                }
        } header: {
            Text(.scriptsLua)
        }
    }

    private var keyboardBar: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(completions, id: \.self) { function in
                    Button {
                        apply(LuaEditing.complete(code, cursor: cursor ?? 0, with: function))
                    } label: {
                        Text(verbatim: function.name).font(.callout.monospaced())
                    }
                    .accessibilityHint(Text(verbatim: function.signature))
                }
                ForEach(Self.snippets, id: \.self) { snippet in
                    Button {
                        let range = selectedRange ?? (code.utf16.count, code.utf16.count)
                        apply(LuaEditing.insertSnippet(snippet, in: code, from: range.0, to: range.1))
                    } label: {
                        Text(
                            verbatim: snippet.components(separatedBy: "\n")[0].replacingOccurrences(of: "|", with: "…")
                        )
                        .font(.callout.monospaced())
                    }
                }
            }
        }
    }

    private var completions: [LuaFunction] {
        guard let cursor, let prefix = LuaEditing.completionPrefix(code, cursor: cursor) else { return [] }
        return LuaEditing.completions(prefix, functions: Self.functions)
    }

    /// The selection as UTF-16 offsets, as LuaEditing counts them
    private var selectedRange: (Int, Int)? {
        guard case .selection(let range) = selection?.indices,
            let start = range.lowerBound.samePosition(in: code.utf16),
            let end = range.upperBound.samePosition(in: code.utf16)
        else { return nil }
        return (
            code.utf16.distance(from: code.utf16.startIndex, to: start),
            code.utf16.distance(from: code.utf16.startIndex, to: end)
        )
    }

    private var cursor: Int? { selectedRange.map { $0.1 } }

    private func indent(before: String, after: String) {
        guard after.utf16.count == before.utf16.count + 1 else { return }
        // The text changes before or after the selection does, so the cursor comes from the two as last seen together
        let cursor = LuaEditing.typedCursor(before: before, after: after, seen: seen)
        let edit = LuaEditing.autoIndent(before: before, after: LuaEdit(after, cursor: cursor))
        if edit.text != after { apply(edit) }
    }

    private func apply(_ edit: LuaEdit) {
        seen = edit
        code = edit.text
        let utf16 = edit.text.utf16
        let at = utf16.index(utf16.startIndex, offsetBy: min(edit.cursor, utf16.count))
        if let index = at.samePosition(in: edit.text) {
            selection = TextSelection(insertionPoint: index)
        }
    }

    private func go(toLine line: Int) {
        apply(LuaEdit(code, cursor: LuaEditing.lineStart(code, line: line)))
        focused = true
    }
}
