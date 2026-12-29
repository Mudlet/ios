import MudletSuggest
import SwiftUI

/// The command history, a sheet over the game screen: a search field, then the pinned commands and the history's
/// commands that match what is typed there, as the session's search ranks them. A row's command goes on the input line
/// with `onPick`; its button sends it at once with `onSend`, and its swipe actions, context menu and VoiceOver actions
/// pin or unpin it and forget it. Picking or sending closes the sheet.
///
/// The search field takes the focus as the sheet opens, so typing, and VoiceOver, start there, unless `searchesAtOnce`
/// is false.
struct HistorySheet: View {
    let state: SuggestionState
    let onPick: (String) -> Void
    let onSend: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var searching: Bool
    @State private var full = false

    init(
        state: SuggestionState, searchesAtOnce: Bool = true, onPick: @escaping (String) -> Void,
        onSend: @escaping (String) -> Void
    ) {
        self.state = state
        self.onPick = onPick
        self.onSend = onSend
        _searching = State(initialValue: searchesAtOnce)
    }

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
            // An active search hides the bar's title and items, and the history opens searching: without this the
            // sheet has neither a heading nor a one-tap way out until the search ends
            .searchPresentationToolbarBehavior(.avoidHidingContent)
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
                    .keyboardShortcut(.cancelAction)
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
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityHint(Text(.historyPutOnLine))
            // Pin, unpin and forget are the command's own actions, as its swipes and context menu are
            .accessibilityAction(
                named: Text(pinned ? LocalizedStringResource.historyUnpin(command) : .historyPin(command))
            ) {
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
            Button {
                onSend(command)
                dismiss()
            } label: {
                Image(systemName: "paperplane")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            // Not `ReachedByKeys`: the down arrow would go from the search to it, not to the command, and Return would
            // send that. Return on the command, then on the line, does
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

    // The note at the top of the list is not read out as it appears, so VoiceOver is told
    private func pin(_ command: String) {
        full = !state.canPin
        if full {
            AccessibilityNotification.Announcement(String(localized: .historyPinsFull(state.maxPins))).post()
        } else {
            state.pin(command)
        }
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
