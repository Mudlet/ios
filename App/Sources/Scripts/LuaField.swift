import MudletCore
import SwiftUI

/// An item's Lua, last on its page (Android's LuaField): monospaced and not corrected, a new line indented as the one
/// above it and a step deeper under one that opens a block, and over the keyboard what Lua types most and Mudlet's
/// functions as a name is typed. Nothing is checked as it is typed: what Apply's check found shows above it, with a
/// button that goes to its line, until the code changes.
struct LuaField: View {
    @Binding var code: String
    /// What Apply's check found, nil too where the page around the field shows it (`ScriptItemNotice`)
    var problem: LuaProblem? = nil
    /// The line that page asks the field to go to, nil again once it has
    var line: Binding<Int?> = .constant(nil)
    @State private var selection: TextSelection?
    /// What was last typed in the field, which alone is indented: a Discard or an Undo changes the code too
    @State private var typed: String?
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
                ScriptItemNotice(problem: problem) { go(toLine: $0) }
            }
            TextEditor(
                text: Binding(
                    get: { code },
                    set: {
                        typed = $0
                        code = $0
                    }), selection: $selection
            )
            .font(.body.monospaced())
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .frame(minHeight: 160)
            .focused($focused)
            .accessibilityLabel(Text(.scriptsLua))
            .onChange(of: line.wrappedValue, initial: true) { _, asked in
                guard let asked else { return }
                line.wrappedValue = nil
                // Once the tab it is on has come to the front, before which it takes no focus
                Task { @MainActor in go(toLine: asked) }
            }
            .onChange(of: code) { before, after in
                let wasTyped = typed == after
                typed = nil
                guard wasTyped, after.utf16.count == before.utf16.count + 1 else { return }
                // The field tells its new text and its new cursor one after the other, in an order of its own:
                // the cursor is read once both have come
                Task { @MainActor in indent(before: before, after: after) }
            }
            .toolbar {
                if focused {
                    ToolbarItemGroup(placement: .keyboard) {
                        keyboardBar
                    }
                }
            }
        } header: {
            Text(.scriptsLua).sectionHeading()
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
        // Something else was typed since
        guard code == after else { return }
        let now = cursor.map { LuaEdit(after, cursor: $0) }
        let typedAt = LuaEditing.typedCursor(before: before, after: after, seen: now)
        let edit = LuaEditing.autoIndent(before: before, after: LuaEdit(after, cursor: typedAt))
        if edit.text != after { apply(edit) }
    }

    private func apply(_ edit: LuaEdit) {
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

/// Why an item does not run: what Apply's check of its Lua found, with a button that goes to its line where the Lua is
/// there, or what Mudlet says of it. The symbol alone is red, which text in is too faint on a page's background
struct ScriptItemNotice: View {
    private let text: LocalizedStringResource
    private let line: Int
    private let go: ((Int) -> Void)?

    init(problem: LuaProblem, go: ((Int) -> Void)? = nil) {
        text =
            problem.line > 0
            ? .scriptsLuaProblemAt(problem.line, problem.message) : .scriptsLuaProblem(problem.message)
        line = problem.line
        self.go = go
    }

    init(error: String) {
        text = .scriptsItemNotRunning(error)
        line = 0
        go = nil
    }

    var body: some View {
        // Grouped only with its button: in a row that is itself a button, a group is left out of what VoiceOver reads
        if let go, line > 0 {
            VStack(alignment: .leading, spacing: 0) {
                label
                Button {
                    go(line)
                } label: {
                    Text(.scriptsLuaGoToLine(line))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
            }
            .accessibilityElement(children: .contain)
        } else {
            label
        }
    }

    private var label: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .accessibilityHidden(true)
        }
    }
}
