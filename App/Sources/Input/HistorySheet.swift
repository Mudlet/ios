import MudletSuggest
import SwiftUI

/// The command history, a sheet over the game screen: a search field, then the pinned commands and the history's
/// commands that match what is typed there, as the session's search ranks them. A row's command goes on the input line
/// with `onPick`; its button sends it at once with `onSend`, and its swipe actions, context menu and VoiceOver actions
/// pin or unpin it and forget it. Picking or sending closes the sheet.
///
/// The search field takes the focus as the sheet opens, so typing, and VoiceOver, start there.
struct HistorySheet: View {
    let state: SuggestionState
    let onPick: (String) -> Void
    let onSend: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searching = true
    @State private var full = false

    var body: some View {
        let typed = query.trimmingCharacters(in: .whitespaces)
        let pinned = state.pinned.filter { FuzzyMatch.score(typed, $0) != nil }
        let answer = state.searchAnswer
        let sent = (answer?.commands ?? []).filter { command in
            !state.pinned.contains { PinnedCommands.same($0, command) }
        }
        NavigationStack {
            List {
                if full {
                    Text(.historyPinsFull(state.maxPins))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if !pinned.isEmpty {
                    Section {
                        ForEach(pinned, id: \.self) { command in
                            row(command, pinned: true)
                        }
                    } header: {
                        Text(.historyPinned)
                    }
                }
                Section {
                    if sent.isEmpty, answer?.query == query {
                        Text(typed.isEmpty ? LocalizedStringResource.historyEmpty : .historyNoMatch)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(sent, id: \.self) { command in
                        row(command, pinned: false)
                    }
                } header: {
                    Text(.historySent)
                }
            }
            .navigationTitle(Text(.historyTitle))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(.historySearch)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label {
                            Text(.historyClose)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                }
            }
        }
        .onChange(of: query, initial: true) {
            full = false
            state.search(query)
        }
    }

    private func row(_ command: String, pinned: Bool) -> some View {
        HStack {
            Button {
                onPick(command)
                dismiss()
            } label: {
                Text(verbatim: command)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                onSend(command)
                dismiss()
            } label: {
                Image(systemName: "paperplane")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(.historySend(command)))
        }
        .swipeActions(edge: .trailing) {
            if !pinned {
                Button(role: .destructive) {
                    forget(command)
                } label: {
                    Label {
                        Text(.historyForget(command))
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .swipeActions(edge: .leading) {
            pinButton(command, pinned: pinned)
                .tint(.accentColor)
        }
        .contextMenu {
            pinButton(command, pinned: pinned)
            if !pinned {
                Button(role: .destructive) {
                    forget(command)
                } label: {
                    Label {
                        Text(.historyForget(command))
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        // One element, as a row of the list: its text, which puts the command on the line, then its buttons as actions
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: command))
        .accessibilityHint(Text(.historyPutOnLine))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onPick(command)
            dismiss()
        }
        .accessibilityAction(named: Text(.historySend(command))) {
            onSend(command)
            dismiss()
        }
        .accessibilityAction(named: Text(pinned ? LocalizedStringResource.historyUnpin(command) : .historyPin(command)))
        {
            pinned ? unpin(command) : pin(command)
        }
        .accessibilityActions {
            if !pinned {
                Button {
                    forget(command)
                } label: {
                    Text(.historyForget(command))
                }
            }
        }
    }

    private func pinButton(_ command: String, pinned: Bool) -> some View {
        Button {
            pinned ? unpin(command) : pin(command)
        } label: {
            Label {
                Text(pinned ? LocalizedStringResource.historyUnpin(command) : .historyPin(command))
            } icon: {
                Image(systemName: pinned ? "pin.slash" : "pin")
            }
        }
    }

    private func pin(_ command: String) {
        full = !state.canPin
        if !full { state.pin(command) }
    }

    private func unpin(_ command: String) {
        full = false
        state.unpin(command)
    }

    private func forget(_ command: String) {
        state.forget(command)
        state.search(query)
    }
}
