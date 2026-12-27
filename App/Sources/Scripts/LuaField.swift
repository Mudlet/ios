import MudletCore
import SwiftUI

/// An item's Lua, last on its page (Android's LuaField): monospaced and not corrected, each line numbered and none
/// wrapped (`LuaEditor`), a new line indented as the one above it and a step deeper under one that opens a block, and
/// over the keyboard what Lua types most and Mudlet's functions as a name is typed (`LuaKeys`). Nothing is checked as it
/// is typed: what Apply's check found shows above it, with a button that goes to its line, until the code changes.
struct LuaField: View {
    @Binding var code: String
    /// What Apply's check found, nil too where the page around the field shows it (`ScriptItemNotice`)
    var problem: LuaProblem? = nil
    /// The line that page asks the field to go to, nil again once it has
    var line: Binding<Int?> = .constant(nil)
    @State private var model = LuaFieldModel()

    /// The id of its row, for a page to scroll to: a page has one Lua field
    static let row = "lua"

    var body: some View {
        Section {
            // One row, as a list makes a row only near the screen: its button would have no Lua to go to
            VStack(alignment: .leading, spacing: 8) {
                if let problem {
                    ScriptItemNotice(problem: problem) { model.go(toLine: $0) }
                    Divider()
                }
                LuaEditor(code: $code, model: model)
            }
            .onChange(of: line.wrappedValue, initial: true) { _, asked in
                guard let asked else { return }
                line.wrappedValue = nil
                // Once the tab it is on has come to the front, before which it takes no focus, and once more later, as
                // the field takes the code of an item read again, if that changed, in a turn of its own with the cursor
                // at its start (`LuaEditorView.follow`)
                DispatchQueue.main.async {
                    DispatchQueue.main.async { model.go(toLine: asked) }
                }
            }
            .id(Self.row)
        } header: {
            Text(.scriptsLua).sectionHeading()
        }
    }
}

/// Over the keyboard while the Lua field has it: Mudlet's functions for the name being typed, then a row of keys that
/// type snippets and the symbols Lua uses most, which a phone's keyboard hides deepest
struct LuaKeys: View {
    let model: LuaFieldModel

    private static let snippets = [
        "if | then\n  \nend", "for i = 1, | do\n  \nend", "function(|)\n  \nend", "matches[|]", "send(\"|\")",
        "echo(\"|\\n\")",
    ]
    // Android's, in its order, then what else Lua is typed with
    private static let symbols = ["(", ")", "\"", "[", "]", "{", "}", "=", "..", "end", "~=", "--"]

    var body: some View {
        VStack(spacing: 0) {
            if !model.offered.isEmpty {
                row {
                    ForEach(model.offered, id: \.self) { function in
                        // Its name alone, as some of the signatures are many screens wide and start with a result
                        key(function.name) { model.complete(function) }
                            .accessibilityHint(Text(verbatim: function.signature))
                    }
                }
            }
            row {
                Button {
                    model.indent()
                } label: {
                    Image(systemName: "arrow.right.to.line")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                        .accessibilityLabel(Text(.luaIndent))
                }
                ForEach(Self.symbols, id: \.self) { symbol in
                    key(symbol) { model.type(symbol) }
                }
                ForEach(Self.snippets, id: \.self) { snippet in
                    key(snippet.components(separatedBy: "\n")[0].replacingOccurrences(of: "|", with: "…")) {
                        model.type(snippet: snippet)
                    }
                }
            }
        }
        .tint(.primary)
        // Lua's in every language: a bracket would otherwise be drawn turned round
        .environment(\.layoutDirection, .leftToRight)
        // Two rows of them over a keyboard leave a phone on its side little of the code
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func row(@ViewBuilder _ keys: () -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4, content: keys)
                .padding(.horizontal, 8)
        }
        .scrollIndicators(.hidden)
    }

    // Labelled with what it types, as Lua is: VoiceOver spells a symbol out
    private func key(_ types: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: types)
                .font(.callout.monospaced())
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
    }
}

extension LuaProblem {
    /// Which line has the mistake, then what Lua says of it
    var words: LocalizedStringResource {
        line > 0 ? .scriptsLuaProblemAt(line, message) : .scriptsLuaProblem(message)
    }
}

/// Why an item does not run: what Apply's check of its Lua found, with a button that goes to its line where the Lua is
/// there, or what Mudlet says of it. The symbol alone is red, which text in is too faint on a page's background
struct ScriptItemNotice: View {
    private let text: LocalizedStringResource
    private let line: Int
    private let go: ((Int) -> Void)?

    init(problem: LuaProblem, go: ((Int) -> Void)? = nil) {
        text = problem.words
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
