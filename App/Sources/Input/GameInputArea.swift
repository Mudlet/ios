import MudletCore
import SwiftUI

/// The bottom of the game screen: the replay bar while a replay plays, the input line with its suggestions and
/// history, the row of the folded Thumb pad's walking figure, the Sound button and the pinned commands, and the movement
/// pad. ⌘↓ on the input line calls `onJumpToNewest`, ⌘C `onCopyConsole` and ⌘A `onSelectAllLines`, while there is one.
struct GameInputArea: View {
    let game: GameSession
    let typed: TypedLine
    var onJumpToNewest: (() -> Void)?
    var onCopyConsole: (() -> Void)?
    var onSelectAllLines: (() -> Void)?
    /// Whether the console holds the pad over the text whole; where it does not, the pad is here instead
    var padFitsOverText = true
    /// The height of the pad here, 0 while it is not
    @Binding var padHeight: CGFloat
    /// What the input line is asked to do as the console's caret leaves, taken and cleared
    @Binding var fromCaret: InputLine.Request?
    /// The input line has one row, whose text is held to what that takes, and the rows over and under it have none
    var oneRow = false
    /// The input line took the keyboard's focus, or lost it
    var onFocused: (Bool) -> Void = { _ in }
    /// Whether something over the screen or on it has Esc for its own, asked as the key is pressed
    var escapeTaken: () -> Bool = { false }
    /// As `InputLine`'s
    var passesFocusOn: () -> Bool = { true }

    @AppStorage(PadSettings.shown) private var padOn = true
    @AppStorage(PadSettings.overText) private var padOverText = true
    @AppStorage(PadSettings.side) private var padSide = "RIGHT"
    @AppStorage(PadSettings.design) private var padDesign = MovementPadDesign.swipe.rawValue

    @State private var suggestions: SuggestionState?
    @State private var request: InputLine.Request?
    @State private var historyShown = false
    @State private var width: CGFloat = 0
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.layoutDirection) private var direction
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if game.replay.playing, !oneRow {
                ReplayBar(
                    replay: game.replay,
                    onPaused: { try? game.engine.setReplayPaused($0) },
                    onFaster: { try? game.engine.changeReplaySpeed(faster: $0) },
                    onStop: { try? game.engine.stopReplay() })
            }
            InputLine(
                typed: typed,
                hiddenInput: game.hidesInput,
                history: game.historyLines,
                request: request,
                onRequestDone: { request = nil },
                onSend: {
                    send($0)
                    return true
                },
                onSendHidden: {
                    sendHidden($0)
                    return true
                },
                onDismissHidden: { game.engine.dismissHidden() },
                onComplete: { game.engine.complete($0, fromHistory: false) },
                ghost: { suggestions?.ghost(input: $0, cursor: $1) },
                onInputChanged: { suggestions?.inputChanged($0, cursor: $1) },
                clearAfterSend: game.settings.value(AppSetting.clearInputAfterSend),
                highlightHistory: game.settings.value(AppSetting.highlightHistory),
                onHistory: game.hidesInput || suggestions == nil ? nil : { historyShown = true },
                onJumpToNewest: onJumpToNewest,
                onCopyConsole: onCopyConsole,
                onSelectAllLines: onSelectAllLines,
                escapeTaken: escapeTaken,
                passesFocusOn: passesFocusOn,
                // A binding on its key comes first, as on Android
                historyKey: !game.keyBindings.contains { $0 == GameShortcuts.binding(.history) },
                oneRow: oneRow,
                onFocused: onFocused
            )
            // Below the accessibility sizes, whose note that nothing completes is a row of its own
            .dynamicTypeSize(...(oneRow ? DynamicTypeSize.xxxLarge : .accessibility5))
            .padding(.horizontal)
            if !oneRow {
                QuickBar(pinned: game.hidesInput ? [] : suggestions?.pinned ?? [], onSend: send) {
                    // Only where the pad would show once unfolded, or the tap would bring nothing back
                    if movementPadShown(
                        game: game, enabled: padOn, width: width, compactHeight: verticalSizeClass == .compact)
                    {
                        UnfoldPadButton()
                    }
                    if game.sounds.buttonShown {
                        SoundButton(allMuted: game.sounds.allMuted) {
                            _ = try? game.engine.setSettings(game.sounds.muteAllSettings)
                        }
                    }
                }
                .padding(.horizontal)
            }
            if !padOverText || !padFitsOverText, !thumbPadFolded(design: padDesign),
                movementPadShown(game: game, enabled: padOn, width: width, compactHeight: verticalSizeClass == .compact)
            {
                // The pad's side is the screen's, in a language written from the right too
                GameMovementPad(game: game)
                    .frame(
                        maxWidth: .infinity,
                        alignment: (padSide == "LEFT") == (direction == .leftToRight) ? .leading : .trailing
                    )
                    .padding(.horizontal)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        padHeight = $0
                    }
                    .onDisappear { padHeight = 0 }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .putAwayForAGame { historyShown = false }
        .sheet(isPresented: $historyShown) {
            if let suggestions {
                HistorySheet(
                    state: suggestions,
                    // On a phone on its side the on-screen keyboard would be over every command
                    searchesAtOnce: verticalSizeClass != .compact || PadConditions.shared.typedWithKeyboard,
                    onPick: { request = .picked($0) }, onSend: send)
            }
        }
        .onAppear {
            let state = CommandSuggestions.state(for: game.name)
            suggestions = state
            state.hiddenChanged(game.hidesInput)
            game.onLine = { [weak state] line in state?.linesShown([line]) }
        }
        .onDisappear {
            game.onLine = nil
            suggestions?.save()
        }
        // The app may be ended once it leaves the front
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { CommandSuggestions.saveAll() }
        }
        .onChange(of: game.hidesInput) { _, hidden in
            suggestions?.hiddenChanged(hidden)
            if hidden { historyShown = false }
        }
        // At first too: a switch to this game asks for the focus as the screen is made, and what is asked for by then is
        // no change
        .onChange(of: fromCaret, initial: true) {
            guard let fromCaret else { return }
            // A script's line that came with the focus is still to be put in
            if case .focus = fromCaret {
                request = InputLine.Request.taking(line: nil, focus: true, current: request)
            } else {
                request = fromCaret
            }
            self.fromCaret = nil
        }
        .onChange(of: game.commandLineRequest, initial: true) { takeRequests() }
        .onChange(of: game.scriptWindows.focusInput, initial: true) { takeRequests() }
    }

    private func takeRequests() {
        let focus = game.scriptWindows.focusInput
        let line = game.commandLineRequest
        if focus { game.scriptWindows.inputFocusTaken() }
        if line != nil { game.commandLineRequest = nil }
        request = InputLine.Request.taking(line: line, focus: focus, current: request)
    }

    private func send(_ line: String) {
        game.engine.send(line)
        suggestions?.sent(line)
    }

    private func sendHidden(_ secret: String) {
        game.engine.sendHidden(secret)
        suggestions?.sentHidden()
    }
}
