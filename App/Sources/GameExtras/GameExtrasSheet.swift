import MudletCore
import SwiftUI

/// The sheet the game screen's menu opens for the game in front: desktop Mudlet's controls for it, and its lag
struct GameExtrasSheet: View {
    let game: GameSession

    @Environment(\.dismiss) private var dismiss
    @AppStorage(PadSettings.shown) private var padOn = true
    @AppStorage(PadSettings.overText) private var padOverText = true
    @State private var refusal: String?

    var body: some View {
        NavigationStack {
            Form {
                if let lag = Lag.of(game.statuses["lag"]) {
                    Section {
                        LagText(lag: lag)
                    }
                }
                GameControls(
                    scriptsStopped: game.scriptsStopped,
                    recording: game.recording,
                    replayPlaying: game.replay.playing,
                    timeStamps: game.statuses["timeStamps"] == "true",
                    onScriptsStopped: refusing(game.engine.setScriptsStopped),
                    onRecording: refusing(game.engine.setReplayRecording),
                    onTimeStamps: refusing(game.engine.setTimeStamps),
                    onPlayReplay: { copy in
                        do throws(EngineRefusal) {
                            try game.engine.playReplay(copy.path)
                            dismiss()
                            return nil
                        } catch {
                            return error.reason
                        }
                    })
                if let folder = game.logFolder {
                    LogList(folder: folder)
                }
                Section {
                    Toggle(isOn: $padOn) {
                        Text(.movementPadSetting)
                    }
                    Toggle(isOn: $padOverText) {
                        Text(.movementPadOverText)
                    }
                    .disabled(!padOn)
                }
            }
            .refusalAlert($refusal)
            .navigationTitle(Text(verbatim: game.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.gameExtrasDone)
                    }
                }
            }
        }
    }

    /// The engine's change, with why it refused it shown
    private func refusing(_ change: @escaping (Bool) throws(EngineRefusal) -> Void) -> (Bool) -> Void {
        { value in
            do throws(EngineRefusal) {
                try change(value)
            } catch {
                refusal = error.reason
            }
        }
    }
}
