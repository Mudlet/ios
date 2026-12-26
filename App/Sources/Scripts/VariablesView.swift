import MudletCore
import SwiftUI

/// The profile's Lua variables, read only, as the desktop editor's Variables view lists them (Android's
/// VariablesScreen): each row its name, type and value, a table opening to its members. Everything is read again as it
/// opens and with Refresh, as the values change all the time. The values are the player's data: nothing logs them.
struct VariablesView: View {
    let variables: LuaVariables
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var whole: Set<[VariableKey]> = []
    @FocusState private var searching: Bool

    var body: some View {
        let rows = variables.rows(query: query)
        List {
            Section {
                Toggle(isOn: Binding(get: { variables.showHidden }, set: { variables.setShowHidden($0) })) {
                    Text(.variablesShowHidden)
                }
                if let leftOut = variables.levels[[]]?.hiddenLeftOut, leftOut > 0, !variables.showHidden {
                    Text(.variablesHiddenLeftOut(leftOut)).font(.footnote)
                }
                if let refusal = variables.refusal {
                    Text(verbatim: refusal).font(.footnote).foregroundStyle(Color.errorText)
                }
            }
            Section {
                ForEach(rows, id: \.self) { row in
                    rowView(row)
                        .padding(.leading, CGFloat(row.depth) * 16)
                }
                if rows.isEmpty, let none { Text(none) }
            }
        }
        .navigationTitle(Text(.scriptsVariables))
        // On an iPad the title bar's end has too little room for the prompt at the largest text sizes
        .searchable(
            text: $query,
            placement: sizeClass == .regular ? .navigationBarDrawer(displayMode: .always) : .automatic,
            prompt: Text(.variablesSearchPrompt)
        )
        .searchFocused($searching)
        .background {
            // Command-F, as a search field takes it in Apple's apps: a button no one sees, for its key command alone
            Button {
                searching = true
            } label: {
                Text(.variablesSearchPrompt)
            }
            .keyboardShortcut("f", modifiers: .command)
            // Of no size, as an accessibility audit takes its words for text over the row in front of it
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .refreshable { variables.refresh() }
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
                // Command-R is the game's Reconnect
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
        .onAppear { variables.refresh() }
    }

    /// Why no variable shows, once they are read
    private var none: LocalizedStringResource? {
        guard let all = variables.levels[[]] else { return nil }
        let text = query.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { return .variablesSearchNone(text) }
        // With some left out, the count of those says it
        return all.hiddenLeftOut > 0 ? nil : .variablesNone
    }

    @ViewBuilder
    private func rowView(_ row: VariableRow) -> some View {
        switch row {
        case .entry(_, let variable, _, let open):
            let path = row.path
            if variable.opens || variable.rowCuts {
                Button {
                    if variable.opens {
                        variables.toggle(path)
                    } else if whole.remove(path) == nil {
                        whole.insert(path)
                    }
                } label: {
                    entryLabel(variable, path: path, open: open)
                }
                .foregroundStyle(.primary)
                .accessibilityElement(children: .combine)
                .accessibilityValue(
                    variable.opens
                        ? Text(open ? LocalizedStringResource.variablesExpanded : .variablesCollapsed)
                        : Text(verbatim: ""))
            } else {
                // Not a disabled button, which VoiceOver would call dimmed: there is nothing more of it to show
                entryLabel(variable, path: path, open: open)
                    .accessibilityElement(children: .combine)
            }
        case .unread:
            Text(.variablesUnread).font(.footnote)
        case .more(let path, let shown, let total, _):
            Button {
                variables.more(path)
            } label: {
                Text(.variablesShowMore(shown, total))
            }
        }
    }

    private func entryLabel(_ variable: Variable, path: [VariableKey], open: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if variable.opens {
                Image(systemName: open ? "chevron.down" : "chevron.right")
                    .font(.footnote)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: variable.shownName)
                        .font(.body.monospaced())
                    if variable.hidden {
                        Text(.variablesHidden).font(.footnote.italic())
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(variable.type.title)
                    if whole.contains(path) {
                        Text(verbatim: variable.value)
                    } else if let preview = preview(variable) {
                        Text(preview)
                    }
                }
                // In the primary colour: the secondary one, at this size, falls short of the contrast the audit asks
                .font(.footnote)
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
