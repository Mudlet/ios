import MudletCore
import SwiftUI

/// The sheet the game screen's menu opens for the game in front: desktop Mudlet's controls for it, and its lag
struct GameExtrasSheet: View {
    let game: GameSession

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let lag = Lag(status: game.statuses["lag"]) {
                    Section {
                        LagText(lag: lag)
                    }
                }
                GameControls(
                    scriptsStopped: game.scriptsStopped,
                    recording: game.recording,
                    replayPlaying: game.replay.playing,
                    timeStamps: game.statuses["timeStamps"] == "true",
                    onScriptsStopped: { try? game.engine.setScriptsStopped($0) },
                    onRecording: { try? game.engine.setReplayRecording($0) },
                    onTimeStamps: { try? game.engine.setTimeStamps($0) },
                    onPlayReplay: { copy in
                        do throws(EngineRefusal) {
                            try game.engine.playReplay(copy.path)
                            dismiss()
                            return nil
                        } catch {
                            return error.reason
                        }
                    })
            }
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
}
