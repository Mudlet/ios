import MudletCore
import SwiftUI

/// The line the player types commands in. Return or the Send button hands the line to `onSend` and leaves the
/// keyboard up. The up and down buttons, and a hardware keyboard's arrows, step through `history` (newest first); the
/// History button beside them calls `onHistory`, and is not there while it is nil or while input is hidden. The
/// completion button, or a hardware Tab, hands the line to `onComplete`, whose answer replaces it; an empty answer says
/// there is none, or after a Tab moves the focus on. `request` from the game screen (a script's command line, a command
/// picked in the history, text a hardware key typed while the console had the focus, Esc) changes the line, which then
/// calls `onRequestDone`.
///
/// While `hiddenInput` holds, a secure field takes the line's place and sends with `onSendHidden`; its close button
/// calls `onDismissHidden`, as Esc does once it is empty, Esc on a field holding text emptying it first, as on the
/// desktop.
///
/// Each change of the line or its cursor goes to `onInputChanged`; `ghost` answers with the rest of the best
/// suggestion for the line as it is, shown greyed after it. A tap on it, a hardware right arrow at the end of the
/// line, or VoiceOver's action puts it on the line without sending it. There is none while input is hidden.
///
/// A line that was sent is emptied, or with `clearAfterSend` off it stays, as desktop Mudlet's does: Send sends it
/// again and the up button goes to the command before it. Desktop's selecting it whole, and its "Highlight history"
/// selecting a recalled command, wait for a text field that takes a selection set with its text.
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
    var onHistory: (() -> Void)?

    @State private var text = ""
    @State private var secret = ""
    @State private var at = HistoryPosition()
    @State private var noCompletion = false
    // The line as it was sent and kept
    @State private var kept: String?
    @FocusState private var focused: Bool
    @FocusState private var secretFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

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

    // The cursor is taken to be at the end, where a recall, a completion and a suggestion put it
    private var cursor: Int { text.utf16.count }

    private var shownGhost: String? {
        ghost(text, cursor)
    }

    // At the accessibility sizes the buttons beside the field would leave it no room, so they go on a row of their own
    private var commandField: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            field
            HStack(spacing: 4) {
                if noCompletion {
                    Text(.inputNoCompletion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                lineButtons
            }
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
    }

    private var field: some View {
        let suggestion = shownGhost
        return TextField(text: $text) {
            Text(.gameInput)
        }
        // A text field's label is only its placeholder: VoiceOver's name for it is its own
        .accessibilityLabel(Text(.gameInput))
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
        // The line's own text first, which a value of the modifier's would otherwise replace, then the suggestion
        .accessibilityValue(suggestion.map { Text(.inputSuggestion(text, text + $0)) } ?? Text(verbatim: text))
        .accessibilityActions {
            if let suggestion {
                Button {
                    accept(suggestion)
                } label: {
                    Text(.inputAcceptSuggestion(text + suggestion))
                }
            }
        }
        // A held modifier leaves the key to what it makes: ⌘↓ Jump to newest, ⇧→ a selection, ⇧Tab the focus back
        .onKeyPress(.upArrow, phases: [.down, .repeat]) { press in
            guard Self.unmodified(press.modifiers), at.canGoBack(history) else { return .ignored }
            back()
            return .handled
        }
        .onKeyPress(.downArrow, phases: [.down, .repeat]) { press in
            guard Self.unmodified(press.modifiers), at.canGoForward else { return .ignored }
            move(at.forward())
            return .handled
        }
        // With nothing to complete, Tab moves the focus on, as Full Keyboard Access needs it to
        .onKeyPress(.tab, phases: [.down, .repeat]) { press in
            Self.unmodified(press.modifiers) && completed() ? .handled : .ignored
        }
        .onKeyPress(.rightArrow, phases: [.down, .repeat]) { press in
            guard Self.unmodified(press.modifiers), let suggestion else { return .ignored }
            accept(suggestion)
            return .handled
        }
        .onChange(of: text) {
            noCompletion = false
            inputChanged()
        }
        .onAppear(perform: inputChanged)
    }

    @ViewBuilder private var lineButtons: some View {
        Button(action: complete) {
            Label {
                Text(.inputComplete)
            } icon: {
                Image(systemName: "arrow.right.to.line")
                    .flipsForRightToLeftLayoutDirection(true)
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

    /// Whether a key was pressed with no modifier the player holds. UIKit marks the arrow keys as the number pad's, so
    /// an arrow's own press is never without a modifier.
    nonisolated static func unmodified(_ modifiers: EventModifiers) -> Bool {
        modifiers.isDisjoint(with: [.command, .option, .control, .shift])
    }

    private var hiddenField: some View {
        Group {
            SecureField(text: $secret) {
                Text(.inputPasswordLabel)
            }
            .accessibilityLabel(Text(.inputPasswordLabel))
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
            Button(action: submitHidden) {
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
        onInputChanged(text, cursor)
    }

    private func show(_ line: String) {
        text = line
        noCompletion = false
        kept = nil
    }

    private func move(_ moved: HistoryPosition) {
        at = moved
        show(moved.shown(history))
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
            kept = nil
        } else {
            kept = line
        }
        // Sending the same line again leaves it as it was, so it is asked for again
        inputChanged()
        focused = true
    }

    // Return ends the field's editing, so the focus is given back for the field that follows, as `submit` does; before
    // the send, as the engine may end hidden input within it
    private func submitHidden() {
        secretFocused = true
        onSendHidden(secret)
        secret = ""
    }

    // The note beside the line is not read out as it appears, so VoiceOver is told
    private func complete() {
        if !completed() {
            noCompletion = true
            AccessibilityNotification.Announcement(String(localized: .inputNoCompletion)).post()
        }
    }

    // Whether the engine had a completion, which then replaces the line
    private func completed() -> Bool {
        let completed = onComplete(text)
        if completed.isEmpty { return false }
        show(completed)
        return true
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
                text += typed
                focused = true
            }
        case .escape:
            if hiddenInput {
                secretFocused = true
                if secret.isEmpty { onDismissHidden() } else { secret = "" }
            } else {
                focused = true
                at = HistoryPosition()
            }
        case .focus:
            if !hiddenInput { focused = true }
        }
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
                .hoverEffect()
                .onTapGesture(perform: onTap)
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}
