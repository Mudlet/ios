import GameController
import MudletCore
import SwiftUI

/// The bottom of the game screen: the replay bar while a replay plays, the input line with its suggestions and
/// history, the row of the Sound button and the pinned commands, and the movement pad.
struct GameInputArea: View {
    let game: GameSession

    // Stored names, as Android's settings of the same names
    @AppStorage("movementPad") private var padOn = true
    @AppStorage("movementPadDesign") private var padDesign = MovementPadDesign.swipe.rawValue

    @State private var suggestions: SuggestionState?
    @State private var request: InputLine.Request?
    @State private var historyShown = false
    @State private var keyboardUp = false
    @State private var hardwareKeyboard = GCKeyboard.coalesced != nil
    @State private var width: CGFloat = 0
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if game.replay.playing {
                ReplayBar(
                    replay: game.replay,
                    onPaused: { try? game.engine.setReplayPaused($0) },
                    onFaster: { try? game.engine.changeReplaySpeed(faster: $0) },
                    onStop: { try? game.engine.stopReplay() })
            }
            InputLine(
                hiddenInput: game.hidesInput,
                history: game.historyLines,
                request: request,
                onRequestDone: { request = nil },
                onSend: send,
                onSendHidden: sendHidden,
                onDismissHidden: { game.engine.dismissHidden() },
                onComplete: { game.engine.complete($0, fromHistory: false) },
                ghost: { suggestions?.ghost(input: $0, cursor: $1) },
                onInputChanged: { suggestions?.inputChanged($0, cursor: $1) },
                onHistory: game.hidesInput || suggestions == nil ? nil : { historyShown = true }
            )
            .padding(.horizontal)
            QuickBar(pinned: game.hidesInput ? [] : suggestions?.pinned ?? [], onSend: send) {
                if game.sounds.buttonShown {
                    SoundButton(allMuted: game.sounds.allMuted) {
                        _ = try? game.engine.setSettings(game.sounds.muteAllSettings)
                    }
                }
            }
            .padding(.horizontal)
            if padShown {
                MovementPad(
                    design: MovementPadDesign(rawValue: padDesign) ?? .swipe,
                    diagonals: PadDiagonals(game: game.name, on: true),
                    onWalk: walk,
                    onHide: { padOn = false },
                    onDesign: { padDesign = $0.rawValue }
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .sheet(isPresented: $historyShown) {
            if let suggestions {
                HistorySheet(state: suggestions, onPick: { request = .picked($0) }, onSend: send)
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
        .onChange(of: game.commandLineRequest, initial: true) { _, line in
            guard let line else { return }
            request = .commandLine(line)
            game.commandLineRequest = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in hardwareKeyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in
            hardwareKeyboard = GCKeyboard.coalesced != nil
        }
    }

    // The window's height is the scene's; a compact height is a phone on its side, too low for the pad
    private var padShown: Bool {
        MovementPadLayout.shown(
            enabled: padOn, hiddenInput: game.hidesInput, hardwareKeyboard: hardwareKeyboard, keyboardUp: keyboardUp,
            width: Int(width), height: verticalSizeClass == .compact ? 0 : MovementPadLayout.minHeight)
    }

    private func send(_ line: String) {
        game.engine.send(line)
        suggestions?.sent(line)
    }

    private func sendHidden(_ secret: String) {
        game.engine.sendHidden(secret)
        suggestions?.sentHidden()
    }

    // The profile's own walking where it binds the number pad's key for the way, else the mapper's word, sent as if
    // typed, so that aliases see it and the history and the suggestions learn it
    private func walk(_ key: MovementKey) {
        switch key.press(game.keyBindings) {
        case .command(let way): send(MapperDirections.word(way, engine: game.engine))
        case .binding(let binding, let text):
            _ = try? game.engine.pressKey(binding.key, modifiers: binding.modifiers, text: text)
        }
    }
}
