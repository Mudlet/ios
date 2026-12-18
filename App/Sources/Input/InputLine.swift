import MudletCore
import SwiftUI

/// The line the player types commands in. Return or the Send button hands the line to `onSend` and leaves the
/// keyboard up. The up and down buttons, and a hardware keyboard's arrows, step through `history` (newest first); the
/// History button beside them calls `onHistory`, and is not there while it is nil or while input is hidden. The
/// completion button, or a hardware Tab, hands the line to `onComplete`, whose answer replaces it; an empty answer says
/// there is none. `request` from the game screen (a script's command line, a command picked in the history, text a
/// hardware key typed while the console had the focus, Esc) changes the line, which then calls `onRequestDone`.
///
/// While `hiddenInput` holds, a secure field takes the line's place and sends with `onSendHidden`; its close button
/// calls `onDismissHidden`, as Esc does once it is empty, Esc on a field holding text emptying it first, as on the
/// desktop.
///
/// Each change of the line or its cursor goes to `onInputChanged`; `ghost` answers with the rest of the best
/// suggestion for the line as it is, shown greyed after it. A tap on it, a hardware right arrow at the end of the
/// line, or VoiceOver's action puts it on the line without sending it. There is none while input is hidden.
///
/// A line that was sent is emptied, or with `clearAfterSend` off it stays, selected whole, as desktop Mudlet's does:
/// typing replaces it, Send sends it again and the up button goes to the command before it. With `highlightHistory`,
/// as desktop's option of that name, a command the up and down buttons bring back is selected whole too.
struct InputLine: View {
    enum Request: Equatable {
        /// A script's sendCmdLine or a link's prompt: the line, replaced
        case commandLine(String)
        /// A command picked in the history: the line, replaced, with the focus
        case picked(String)
        /// What a hardware key typed while the console had the focus: in at the cursor, with the focus
        case typed(String)
        /// A hardware Esc, as in desktop's command line
        case escape
        /// The focus, as after a prompt: link in a label
        case focus
    }

    let hiddenInput: Bool
    let history: [String]
    var request: Request?
    var onRequestDone: () -> Void = {}
    let onSend: (String) -> Void
    let onSendHidden: (String) -> Void
    let onDismissHidden: () -> Void
    let onComplete: (String) -> String
    var ghost: (_ input: String, _ cursor: Int) -> String? = { _, _ in nil }
    var onInputChanged: (_ input: String, _ cursor: Int) -> Void = { _, _ in }
    var clearAfterSend = true
    var highlightHistory = true
    var onHistory: (() -> Void)?

    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var secret = ""
    @State private var at = HistoryPosition()
    @State private var noCompletion = false
    // The line as it was sent and kept
    @State private var kept: String?
    @FocusState private var focused: Bool
    @FocusState private var secretFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if hiddenInput {
                hiddenField
            } else {
                commandField
            }
        }
        .onChange(of: hiddenInput) { wasHidden, hidden in
            let hadFocus = wasHidden ? secretFocused : focused
            if !hidden { secret = "" }
            noCompletion = false
            if hadFocus {
                if hidden { secretFocused = true } else { focused = true }
            }
        }
        .onChange(of: request, initial: true) {
            guard let request else { return }
            handle(request)
            onRequestDone()
        }
    }

    private var cursor: Int? {
        guard case .selection(let range) = selection?.indices, range.isEmpty, range.lowerBound <= text.endIndex else {
            return selection == nil ? text.utf16.count : nil
        }
        return text.utf16.distance(from: text.startIndex, to: range.lowerBound)
    }

    private var shownGhost: String? {
        guard let cursor, cursor == text.utf16.count else { return nil }
        return ghost(text, cursor)
    }

    private var commandField: some View {
        Group {
            let suggestion = shownGhost
            TextField(text: $text, selection: $selection) {
                Text(.gameInput)
            }
            .focused($focused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.send)
            .onSubmit(submit)
            .overlay(alignment: .leading) {
                if let suggestion {
                    GhostText(typed: text, ghost: suggestion) { accept(suggestion) }
                }
            }
            .accessibilityValue(suggestion.map { Text(.inputSuggestion(text + $0)) } ?? Text(verbatim: ""))
            .accessibilityActions {
                if let suggestion {
                    Button {
                        accept(suggestion)
                    } label: {
                        Text(.inputAcceptSuggestion(text + suggestion))
                    }
                }
            }
            .onKeyPress(.upArrow) {
                guard at.canGoBack(history) else { return .ignored }
                back()
                return .handled
            }
            .onKeyPress(.downArrow) {
                guard at.canGoForward else { return .ignored }
                move(at.forward())
                return .handled
            }
            .onKeyPress(.tab) {
                complete()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard let suggestion else { return .ignored }
                accept(suggestion)
                return .handled
            }
            .onChange(of: text) {
                noCompletion = false
                inputChanged()
            }
            .onChange(of: selection) { inputChanged() }
            .onAppear(perform: inputChanged)
            if noCompletion {
                Text(.inputNoCompletion)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Button(action: complete) {
                Label {
                    Text(.inputComplete)
                } icon: {
                    Image(systemName: "arrow.right.to.line")
                }
            }
            .labelStyle(.iconTarget)
            if let onHistory {
                Button(action: onHistory) {
                    Label {
                        Text(.historyOpen)
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                .labelStyle(.iconTarget)
                .keyboardShortcut("r", modifiers: .control)
            }
            Button(action: back) {
                Label {
                    Text(.inputHistoryPrevious)
                } icon: {
                    Image(systemName: "arrow.up")
                }
            }
            .labelStyle(.iconTarget)
            .disabled(!at.canGoBack(history))
            Button {
                move(at.forward())
            } label: {
                Label {
                    Text(.inputHistoryNext)
                } icon: {
                    Image(systemName: "arrow.down")
                }
            }
            .labelStyle(.iconTarget)
            .disabled(!at.canGoForward)
            Button(action: submit) {
                Label {
                    Text(.inputSend)
                } icon: {
                    Image(systemName: "paperplane.fill")
                }
            }
            .labelStyle(.iconTarget)
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
    }

    private var hiddenField: some View {
        Group {
            SecureField(text: $secret) {
                Text(.inputPasswordLabel)
            }
            .focused($secretFocused)
            .submitLabel(.send)
            .onSubmit(submitHidden)
            Button(action: onDismissHidden) {
                Label {
                    Text(.inputPasswordClose)
                } icon: {
                    Image(systemName: "xmark")
                }
            }
            .labelStyle(.iconTarget)
            Button {
                submitHidden()
                secretFocused = true
            } label: {
                Label {
                    Text(.inputSend)
                } icon: {
                    Image(systemName: "paperplane.fill")
                }
            }
            .labelStyle(.iconTarget)
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
    }

    private func inputChanged() {
        if hiddenInput { return }
        onInputChanged(text, cursor ?? text.utf16.count)
    }

    private func show(_ line: String, selectedWhole: Bool = false) {
        text = line
        noCompletion = false
        kept = nil
        select(whole: selectedWhole)
    }

    // A selection set with the text it is in is lost: the field takes the new text after the binding's update, and with
    // it a selection of its own, so the selection follows on the next turn of the run loop, over the text as it is then
    private func select(whole: Bool) {
        Task { @MainActor in
            selection = TextSelection(range: whole ? text.startIndex..<text.endIndex : text.endIndex..<text.endIndex)
        }
    }

    private func move(_ moved: HistoryPosition) {
        at = moved
        show(moved.shown(history), selectedWhole: highlightHistory && moved.position >= 0)
    }

    // A kept line is the history's newest already, so the way back from it starts at the command before
    private func back() {
        let from = !at.canGoForward && text == kept && text == history.first ? HistoryPosition(position: 0) : at
        move(from.back(history, typed: text))
    }

    private func submit() {
        let line = text
        onSend(line)
        at = HistoryPosition()
        if clearAfterSend || line.isEmpty {
            text = ""
            selection = nil
            kept = nil
        } else {
            kept = line
            select(whole: true)
        }
        // Sending the same line again leaves it as it was, so it is asked for again
        inputChanged()
        focused = true
    }

    private func submitHidden() {
        onSendHidden(secret)
        secret = ""
    }

    private func complete() {
        let completed = onComplete(text)
        if completed.isEmpty {
            noCompletion = true
        } else {
            show(completed)
        }
    }

    private func accept(_ suggestion: String) {
        show(text + suggestion)
        focused = true
    }

    private func handle(_ request: Request) {
        switch request {
        case .commandLine(let line):
            at = HistoryPosition()
            show(line)
        case .picked(let line):
            at = HistoryPosition()
            show(line)
            if !hiddenInput { focused = true }
        case .typed(let typed):
            if hiddenInput {
                secret += typed
                secretFocused = true
            } else {
                let range = selectedRange ?? text.endIndex..<text.endIndex
                // In UTF-16 units: what is typed can join the character before it, as a combining accent does
                let at = text.utf16.distance(from: text.startIndex, to: range.lowerBound) + typed.utf16.count
                text.replaceSubrange(range, with: typed)
                let end = text.utf16.index(text.startIndex, offsetBy: min(at, text.utf16.count))
                selection = TextSelection(range: end..<end)
                focused = true
            }
        case .escape:
            if hiddenInput {
                secretFocused = true
                if secret.isEmpty { onDismissHidden() } else { secret = "" }
            } else {
                focused = true
                at = HistoryPosition()
                selection = TextSelection(range: text.startIndex..<text.endIndex)
            }
        case .focus:
            if !hiddenInput { focused = true }
        }
    }

    private var selectedRange: Range<String.Index>? {
        guard case .selection(let range) = selection?.indices, range.upperBound <= text.endIndex else { return nil }
        return range
    }
}

/// The rest of the best suggestion, greyed after the typed text: drawn over the field, not put in its text, so the
/// keyboard's own suggestions and VoiceOver read only what was typed. The typed text is laid out again, hidden, to
/// find where the ghost starts.
private struct GhostText: View {
    let typed: String
    let ghost: String
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: typed).hidden()
            Text(verbatim: ghost)
                .foregroundStyle(.secondary)
                .onTapGesture(perform: onTap)
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}
