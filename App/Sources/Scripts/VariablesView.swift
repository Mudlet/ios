import MudletCore
import SwiftUI

/// The profile's Lua variables, read only, as the desktop editor's Variables view lists them (Android's
/// VariablesScreen): each row its name, type and value, a table opening to its members. Everything is read again as it
/// opens and with Refresh, as the values change all the time. The values are the player's data: nothing logs them.
struct VariablesView: View {
    let variables: LuaVariables
    @State private var query = ""
    @State private var whole: Set<[VariableKey]> = []

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { variables.showHidden }, set: { variables.setShowHidden($0) })) {
                    Text(.variablesShowHidden)
                }
                if let leftOut = variables.levels[[]]?.hiddenLeftOut, leftOut > 0, !variables.showHidden {
                    Text(.variablesHiddenLeftOut(leftOut)).font(.footnote).foregroundStyle(.secondary)
                }
                if let refusal = variables.refusal {
                    Text(verbatim: refusal).font(.footnote).foregroundStyle(.red)
                }
            }
            Section {
                ForEach(variables.rows(query: query), id: \.self) { row in
                    rowView(row)
                        .padding(.leading, CGFloat(row.depth) * 16)
                }
            }
        }
        .navigationTitle(Text(.scriptsVariables))
        .searchable(text: $query, prompt: Text(.variablesSearchPrompt))
        .refreshable { await variables.refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    variables.refresh()
                } label: {
                    Label {
                        Text(.variablesRefresh)
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .onAppear { variables.refresh() }
    }

    @ViewBuilder
    private func rowView(_ row: VariableRow) -> some View {
        switch row {
        case .entry(_, let variable, _, let open):
            let path = row.path
            Button {
                if variable.opens {
                    variables.toggle(path)
                } else if variable.rowCuts {
                    if whole.remove(path) == nil { whole.insert(path) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    if variable.opens {
                        Image(systemName: open ? "chevron.down" : "chevron.right")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: variable.shownName)
                            .font(.body.monospaced())
                            .foregroundStyle(variable.hidden ? .secondary : .primary)
                        HStack(alignment: .firstTextBaseline) {
                            Text(variable.type.title)
                            if whole.contains(path) {
                                Text(verbatim: variable.value)
                            } else if let preview = preview(variable) {
                                Text(preview)
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle(.primary)
            .disabled(!variable.opens && !variable.rowCuts)
            .accessibilityElement(children: .combine)
            .accessibilityValue(
                variable.opens
                    ? Text(open ? LocalizedStringResource.variablesExpanded : .variablesCollapsed) : Text(verbatim: ""))
        case .unread:
            Text(.variablesUnread).font(.footnote).foregroundStyle(.secondary)
        case .more(let path, let shown, let total, _):
            Button {
                variables.more(path)
            } label: {
                Text(.variablesShowMore(shown, total))
            }
        }
    }

    private func preview(_ variable: Variable) -> LocalizedStringResource? {
        switch variable.preview {
        case .text(let text): .variablesQuoted(text)
        case .value(let value): .variablesValue(value)
        case .emptyTable: .variablesEmptyTable
        case .items(let count): .variablesItems(count)
        case .keys(let count): .variablesKeys(count)
        case .function, .other: nil
        }
    }
}

extension VariableType {
    var title: LocalizedStringResource {
        switch self {
        case .string: .variablesTypeString
        case .number: .variablesTypeNumber
        case .boolean: .variablesTypeBoolean
        case .table: .variablesTypeTable
        case .function: .variablesTypeFunction
        case .other: .variablesTypeOther
        }
    }
}
