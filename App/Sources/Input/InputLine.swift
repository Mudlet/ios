import MudletCore
import SwiftUI
import UIKit

/// The line the player types commands in, which `typed` keeps. Return or the Send button hands the line to `onSend` and leaves the
/// keyboard up. The up and down buttons, and a hardware keyboard's arrows, step through `history` (newest first); the
/// History button beside them calls `onHistory`, as Control+R does unless `historyKey` is off, and is not there while
/// it is nil or while input is hidden. The completion button, or a hardware Tab, hands the line to `onComplete`, whose
/// answer replaces it; an empty answer says there is none, or after a Tab moves the focus on. `request` from the game
/// screen (a script's command line, a command picked in the history, text a hardware key typed while the console had
/// the focus) changes the line, which then calls `onRequestDone`.
///
/// A hardware Esc selects the line whole, and the up button starts from the newest command again, as on the desktop,
/// unless `escapeTaken` says that the key is for something else on the screen, such as an open search.
///
/// A hardware ⌘↓ calls `onJumpToNewest` while there is one, as the field would take it as the end of its text, and ⌘C
/// `onCopyConsole`, which copies the console's selected lines ahead of the field's own text, as on desktop.
///
/// While `hiddenInput` holds, a secure field takes the line's place and sends with `onSendHidden`; its close button
/// calls `onDismissHidden`, as Esc does once it is empty, Esc on a field holding text emptying it first, as on the
/// desktop.
///
/// Each change of the line or its cursor goes to `onInputChanged`; `ghost` answers with the rest of the best
/// suggestion for the line as it is with the cursor at its end, shown greyed after it. A tap on it, a hardware arrow
/// that points at it, or VoiceOver's action puts it on the line without sending it. There is none while input is hidden.
///
/// A line that was sent is emptied, or with `clearAfterSend` off it stays, selected whole, as desktop Mudlet's does:
/// typing replaces it, Send sends it again and the up button goes to the command before it. With `highlightHistory`,
/// as desktop's option of that name, a command the up and down buttons bring back is selected whole too.
struct InputLine: View {
    enum Request: Equatable {
        /// A script's sendCmdLine or a link's prompt: the line, replaced
        case commandLine(String)
        /// A command picked in the history, or a script's line with the focus a label's prompt: link asks for: the
        /// line, replaced, with the focus
        case picked(String)
        /// What a hardware key typed while the console had the focus: in at the cursor, with the focus
        case typed(String)
        /// The focus, as after a prompt: link in a label, or a switch to this game
        case focus

        /// The request after a script's line and the focus a label's prompt: link asks for, which can come together:
        /// handled in one place, the line first, so that neither replaces the other's request
        static func taking(line: String?, focus: Bool, current: Request?) -> Request? {
            let focused = focus || current?.givesFocus == true
            if let line { return focused ? .picked(line) : .commandLine(line) }
            guard focus else { return current }
            if case .commandLine(let line) = current { return .picked(line) }
            return current?.givesFocus == true ? current : .focus
        }

        private var givesFocus: Bool {
            switch self {
            case .picked, .typed, .focus: true
            case .commandLine: false
            }
        }
    }

    @Bindable var typed: TypedLine
    let hiddenInput: Bool
    let history: [String]
    var request: Request?
    var onRequestDone: () -> Void = {}
    /// Each says whether it went: what did not stays on the line
    let onSend: (String) -> Bool
    let onSendHidden: (String) -> Bool
    let onDismissHidden: () -> Void
    let onComplete: (String) -> String
    var ghost: (_ input: String, _ cursor: Int) -> String? = { _, _ in nil }
    var onInputChanged: (_ input: String, _ cursor: Int) -> Void = { _, _ in }
    var clearAfterSend = true
    var highlightHistory = true
    var onHistory: (() -> Void)?
    var onJumpToNewest: (() -> Void)?
    var onCopyConsole: (() -> Void)?
    var onSelectAllLines: (() -> Void)?
    var escapeTaken: () -> Bool = { false }
    /// Whether the field that takes the other's place, as the game starts or stops hiding what is typed, takes the focus
    /// that one had: not under a screen, which the keyboard would come up over
    var passesFocusOn: () -> Bool = { true }
    var historyKey = true
    /// The buttons stay beside the field, however little they leave it: there is no room for a row under it
    var oneRow = false
    /// One of its fields took the keyboard's focus, or none has it any more
    var onFocused: (Bool) -> Void = { _ in }

    @State private var secret = ""
    @State private var secretField = FieldOfLine()
    @State private var noCompletion = false
    @Environment(\.dynamicTypeSize) private var textSize
    /// While a line kept once sent is still to be selected in the field
    @State private var selectingKept: (line: String, task: Task<Void, Never>)?
    /// The selection asked for with the focus: a field puts its cursor at the text's end as the focus comes to it
    @State private var focusAsked: (text: String, selection: TextSelection?, at: ContinuousClock.Instant)?
    @State private var beforeHidden: (text: String, selection: TextSelection?)?
    @FocusState private var focused: Bool
    @State private var linesKeyTaken = false
    @FocusState private var secretFocused: Bool
    @AccessibilityFocusState private var completeFocused: Bool
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.keysAbove) private var keysAbove

    var body: some View {
        HStack(spacing: 4) {
            if hiddenInput {
                hiddenField
            } else {
                commandField
            }
        }
        // As tall as it is: a least height alone lets a screen short of room squeeze it to that, and what it draws
        // then goes over the text above it and under the keyboard
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: hiddenInput) { wasHidden, hidden in
            let hadFocus = wasHidden ? secretFocused : focused
            if !hidden { secret = "" }
            noCompletion = false
            // The line's field goes while the password's shows, and what was selected in it with it
            if hidden {
                beforeHidden = (text, typed.selection)
            } else if let before = beforeHidden {
                beforeHidden = nil
                if before.text == text { typed.selection = before.selection }
            }
            if hadFocus, passesFocusOn() {
                if hidden { secretFocused = true } else { takeFocus() }
            }
        }
        .onChange(of: secret.isEmpty) { typed.hiddenTyped = !secret.isEmpty }
        .onChange(of: focused || secretFocused) { _, has in
            onFocused(has)
        }
        .onChange(of: request, initial: true) {
            guard let request else { return }
            handle(request)
            onRequestDone()
        }
    }

    private var text: String { typed.text }

    private var at: HistoryPosition {
        get { typed.at }
        nonmutating set { typed.at = newValue }
    }

    private var kept: String? {
        get { typed.kept }
        nonmutating set { typed.kept = newValue }
    }

    private var shownGhost: String? {
        typed.selected.isEmpty ? ghost(text, typed.selected.upperBound) : nil
    }

    /// The way the line runs, and the ghost after it: that of its first letter, or the app's while it has none
    private var lineDirection: LayoutDirection {
        Self.writtenFromTheRight(text, else: layoutDirection == .rightToLeft) ? .rightToLeft : .leftToRight
    }

    /// The line and where it is selected, for the changes of either
    private struct Edited: Equatable {
        let text: String
        let selected: Range<Int>
    }

    // What VoiceOver says of a line that typing replaces, as Android's
    private var selectedHint: Text? {
        // A tap that brings the focus puts the cursor where it is, so before that typing replaces nothing
        guard focused, typed.selectedWhole else { return nil }
        if text == kept { return Text(.inputKept) }
        return text == typed.recalled ? Text(.inputRecalled) : nil
    }

    private var commandField: some View {
        FieldAndButtonsLayout(spacing: 4, oneRow: oneRow) {
            field
                .frame(minHeight: 44)
            // Large, the row has no room for the note beside its buttons
            let layout =
                textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                if noCompletion {
                    Text(.inputNoCompletion)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                // Larger than this, the symbols do not fit their places in a row of six
                HStack(spacing: 4) { lineButtons }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
    }

    private var field: some View {
        let suggestion = shownGhost
        let towardsGhost: KeyEquivalent = lineDirection == .rightToLeft ? .leftArrow : .rightArrow
        return TextField(text: $typed.text, selection: $typed.selection, prompt: nil, axis: nil) {
            Text(.gameInput)
        }
        // A text field's label is only its placeholder: VoiceOver's name for it is its own
        .accessibilityLabel(Text(.gameInput))
        .focused($focused)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.send)
        .onSubmit(submit)
        .returnKeepsFocus(focused, line: typed.field, perform: submit)
        .overlay(alignment: .leading) {
            if let suggestion {
                GhostText(typed: text, ghost: suggestion) { accept(suggestion) }
            }
        }
        .environment(\.layoutDirection, lineDirection)
        // The line's own text first, which a value of the modifier's would otherwise replace, then the suggestion
        .accessibilityValue(suggestion.map { Text(.inputSuggestion(text, text + $0)) } ?? Text(verbatim: text))
        .accessibilityHint(selectedHint ?? Text(verbatim: ""))
        .accessibilityActions {
            if let suggestion {
                Button {
                    accept(suggestion)
                } label: {
                    Text(.inputAcceptSuggestion(text + suggestion))
                }
            }
        }
        // Before the key reaches the field, so that what it types replaces the kept line
        .onKeyPress(phases: .all) { press in
            BindingProbe.log("field \(press.phase)")
            return .ignored
        }
        .onKeyPress(phases: .down) { _ in
            selectKeptNow()
            return .ignored
        }
        // A held modifier leaves the key to what it makes: ⇧→ a selection, ⇧Tab the focus back
        .onKeyPress(.upArrow, phases: [.down, .repeat]) { press in
            guard Self.unmodified(press.modifiers), !keysAbove.take(press), at.canGoBack(history) else {
                return .ignored
            }
            back()
            return .handled
        }
        // Before the field, which would take ⌘↓ as the end of its text and keep it from Jump to newest's shortcut
        .onKeyPress(.downArrow, phases: [.down, .repeat]) { press in
            if keysAbove.take(press) { return .ignored }
            if let onJumpToNewest, Self.commandAlone(press.modifiers) {
                onJumpToNewest()
                return .handled
            }
            guard Self.unmodified(press.modifiers), at.canGoForward else { return .ignored }
            move(at.forward())
            return .handled
        }
        .onKeyPress(keys: ["a", "c"], phases: [.down, .repeat]) { press in linesKey(press) }
        .onKeyPress(.escape, phases: .down) { press in escape(press) }
        // With nothing to complete, Tab moves the focus on, as Full Keyboard Access needs it to
        .onKeyPress(.tab, phases: [.down, .repeat]) { press in
            Self.unmodified(press.modifiers) && !keysAbove.take(press) && completed() ? .handled : .ignored
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard Self.unmodified(press.modifiers), !keysAbove.take(press), press.key == towardsGhost, let suggestion
            else { return .ignored }
            accept(suggestion)
            return .handled
        }
        .onChange(of: Edited(text: text, selected: typed.selected)) {
            noCompletion = false
            inputChanged()
        }
        .onChange(of: focused) {
            // Long after, the player's own tap brings the focus, and the cursor to where it is
            guard focused, let asked = focusAsked else { return }
            focusAsked = nil
            if let selection = asked.selection, asked.text == text, ContinuousClock.now - asked.at < .seconds(1) {
                typed.selection = selection
            }
        }
        .onAppear(perform: inputChanged)
    }

    @ViewBuilder private var lineButtons: some View {
        // iOS has no gesture that lowers a text field's keyboard, as Android's Back does, and the movement pad shows
        // only once it is down. First, so the other buttons stay where they are as it comes and goes
        if PadConditions.shared.keyboardUp && focused {
            Button {
                focused = false
                // The button goes with the keyboard, from under VoiceOver's cursor: its neighbour takes it
                completeFocused = true
            } label: {
                Label {
                    Text(.inputHideKeyboard)
                } icon: {
                    Image(systemName: "keyboard.chevron.compact.down")
                }
            }
            .labelStyle(.iconTarget)
        }
        Button(action: complete) {
            Label {
                Text(.inputComplete)
            } icon: {
                Image(systemName: "arrow.right.to.line")
                    .flipsForRightToLeftLayoutDirection(true)
            }
        }
        .labelStyle(.iconTarget)
        .accessibilityFocused($completeFocused)
        if let onHistory {
            Button(action: onHistory) {
                Label {
                    Text(.historyOpen)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
            }
            .labelStyle(.iconTarget)
            .keyboardShortcut(historyKey ? KeyboardShortcut.game(.history) : nil)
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

    /// Whether text runs from the right: by its first letter, as the field runs it, or with none as `else` says
    nonisolated static func writtenFromTheRight(_ text: String, else fallback: Bool) -> Bool {
        guard let letter = text.unicodeScalars.first(where: \.properties.isAlphabetic) else { return fallback }
        // The blocks of the scripts written from the right, as Swift gives no letter's direction
        return switch letter.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
        default: false
        }
    }

    /// Whether a key was pressed with no modifier the player holds. UIKit marks the arrow keys as the number pad's, so
    /// an arrow's own press is never without a modifier.
    nonisolated static func unmodified(_ modifiers: EventModifiers) -> Bool {
        modifiers.isDisjoint(with: held)
    }

    /// Whether a key was pressed with Command and no other modifier the player holds
    nonisolated static func commandAlone(_ modifiers: EventModifiers) -> Bool {
        modifiers.intersection(held) == .command
    }

    private nonisolated static let held: EventModifiers = [.command, .option, .control, .shift]

    private var hiddenField: some View {
        Group {
            SecureField(text: $secret) {
                Text(.inputPasswordLabel)
            }
            .accessibilityLabel(Text(.inputPasswordLabel))
            .focused($secretFocused)
            .submitLabel(.send)
            .onSubmit(submitHidden)
            .returnKeepsFocus(secretFocused, secure: true, line: secretField, perform: submitHidden)
            .onKeyPress(keys: ["a", "c"], phases: [.down, .repeat]) { press in linesKey(press) }
            // Not as it repeats: held a moment too long, the one that empties the field would close it as well
            .onKeyPress(.escape, phases: .down) { press in escape(press) }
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

    /// ⌘A and ⌘C for the console's lines, before the field takes them for its own text
    private func linesKey(_ press: KeyPress) -> KeyPress.Result {
        // The repeats of a key held go where its press went, though a copy ends what there was to copy
        if press.phase == .down {
            let act = press.key == "a" ? onSelectAllLines : onCopyConsole
            linesKeyTaken = act != nil && Self.commandAlone(press.modifiers) && !keysAbove.take(press)
            if linesKeyTaken { act?() }
        }
        return linesKeyTaken ? .handled : .ignored
    }

    private func inputChanged() {
        if hiddenInput { return }
        onInputChanged(text, typed.selected.upperBound)
    }

    private func show(_ line: String, whole: Bool = false) {
        typed.put(line, whole: whole)
        noCompletion = false
        kept = nil
        typed.recalled = nil
    }

    private func move(_ moved: HistoryPosition) {
        at = moved
        // The line being typed, below the newest command, is as it was left
        let recalls = highlightHistory && moved.canGoForward
        show(moved.shown(history), whole: recalls)
        if recalls { typed.recalled = text }
    }

    // A kept line is the history's newest already, so the way back from it starts at the command before
    private func back() {
        let from = !at.canGoForward && text == kept && text == history.first ? HistoryPosition(position: 0) : at
        move(from.back(history, typed: text))
    }

    private func submit() {
        let line = text
        guard onSend(line) else {
            focused = true
            return
        }
        at = HistoryPosition()
        show(clearAfterSend ? "" : line, whole: true)
        if !text.isEmpty { kept = line }
        // Sending the same line again leaves it as it was, so it is asked for again
        inputChanged()
        takeFocus()
        if !text.isEmpty { selectKept(line) }
    }

    /// Selects the kept line in the field itself: Return ends its editing, and the field that takes the focus back puts
    /// its cursor at the end, while the selection SwiftUI holds is unchanged and so is not given to it again. Twice, as
    /// the field may still be giving the focus up the first time; a key pressed before then selects it at once.
    private func selectKept(_ line: String) {
        selectingKept?.task.cancel()
        let task = Task {
            var times = 0
            for _ in 0..<10 where times < 2 {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                guard !hiddenInput, text == line else { break }
                if focused && Self.selectAll() { times += 1 }
            }
            selectingKept = nil
        }
        selectingKept = (line, task)
    }

    private func selectKeptNow() {
        guard let kept = selectingKept else { return }
        kept.task.cancel()
        selectingKept = nil
        // Not what a script has put in its place since
        if text == kept.line { _ = Self.selectAll() }
    }

    /// Whether the field with the focus selected its whole text
    private static func selectAll() -> Bool {
        UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
    }

    /// Gives the line the focus, with what is selected of it now
    private func takeFocus() {
        // With the focus there already, the ask would wait for the next time the player's own tap brings it
        if !focused { focusAsked = (text, typed.selection, .now) }
        focused = true
    }

    // Return ends the field's editing, so the focus is given back for the field that follows, as `submit` does; before
    // the send, as the engine may end hidden input within it
    private func submitHidden() {
        secretFocused = true
        if onSendHidden(secret) { putSecret("") }
    }

    private func putSecret(_ characters: String) {
        secretField.hold(characters)
        secret = characters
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

    // A focused field has the key before the key commands do, and even under a sheet: what is over it comes first
    private func escape(_ press: KeyPress) -> KeyPress.Result {
        if keysAbove.take(press) || escapeTaken() { return .ignored }
        if hiddenInput {
            if secret.isEmpty { onDismissHidden() } else { putSecret("") }
        } else {
            at = HistoryPosition()
            typed.put(text, whole: true)
        }
        return .handled
    }

    private func accept(_ suggestion: String) {
        show(text + suggestion)
        takeFocus()
    }

    private func handle(_ request: Request) {
        switch request {
        case .commandLine(let line):
            at = HistoryPosition()
            show(line)
        case .picked(let line):
            at = HistoryPosition()
            show(line)
            if hiddenInput { secretFocused = true } else { takeFocus() }
        case .typed(let characters):
            if hiddenInput {
                putSecret(secret + characters)
                secretFocused = true
            } else {
                typed.insert(characters)
                takeFocus()
            }
        case .focus:
            if hiddenInput { secretFocused = true } else { takeFocus() }
        }
    }
}

/// The field, and its buttons at the trailing end: beside it while they leave it half the line, else on a row of their
/// own under it (`InputLineRow`), unless there is `oneRow` alone
private struct FieldAndButtonsLayout: Layout {
    let spacing: CGFloat
    let oneRow: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let field = subviews.first, let buttons = subviews.last, subviews.count == 2 else { return .zero }
        let buttonsSize = buttons.sizeThatFits(.unspecified)
        let width = proposal.width ?? field.sizeThatFits(.unspecified).width + spacing + buttonsSize.width
        if beside(width, buttonsSize) {
            let fieldWidth = width - spacing - buttonsSize.width
            let fieldSize = field.sizeThatFits(ProposedViewSize(width: fieldWidth, height: nil))
            return CGSize(width: width, height: max(fieldSize.height, buttonsSize.height))
        }
        let fieldSize = field.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let underSize = buttons.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: fieldSize.height + spacing + underSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let field = subviews.first, let buttons = subviews.last, subviews.count == 2 else { return }
        let buttonsSize = buttons.sizeThatFits(.unspecified)
        if beside(bounds.width, buttonsSize) {
            field.place(
                at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                proposal: ProposedViewSize(width: bounds.width - spacing - buttonsSize.width, height: nil))
            buttons.place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(buttonsSize))
        } else {
            let fieldHeight = field.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            field.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: fieldHeight))
            buttons.place(
                at: CGPoint(x: bounds.maxX, y: bounds.minY + fieldHeight + spacing), anchor: .topTrailing,
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func beside(_ width: CGFloat, _ buttons: CGSize) -> Bool {
        oneRow || InputLineRow.beside(width: width, buttons: buttons.width, spacing: spacing)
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
