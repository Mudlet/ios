import MudletCore
import SwiftUI
import os

/// The sheet the game screen's menu opens for the game in front: desktop Mudlet's controls for it, and its lag
struct GameExtrasSheet: View {
    let game: GameSession
    let profile: Profile?

    @Environment(\.dismiss) private var dismiss
    @AppStorage(PadSettings.shown) private var padOn = true
    @AppStorage(PadSettings.overText) private var padOverText = true
    @State private var refusal: String?

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "GameExtrasSheet")

    var body: some View {
        NavigationStack {
            Form {
                let lag = Lag.of(game.statuses["lag"])
                if profile != nil || lag != nil {
                    Section {
                        if let profile { AddressText(host: profile.host, port: profile.port, tls: profile.tls) }
                        if let lag { LagText(lag: lag) }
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
                    },
                    onShareReplay: shareReplay)
                LogList(folder: game.logFolder)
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
            .task {
                let every = UserDefaults.standard.integer(forKey: "stopProbeEvery")
                guard every > 0 else { return }
                var n = 0
                while !Task.isCancelled {
                    n += 1
                    game.status("lag", value: "0.\(100 + n % 800) 0.001")
                    try? await Task.sleep(for: .milliseconds(every))
                }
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
                    .keyboardShortcut(.defaultAction)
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

    // Mudlet saves a replay beside the logs, in the profile's log folder
    private var shareReplay: (() -> URL?)? {
        guard let file = game.shareableReplay else { return nil }
        let folder = game.logFolder
        return {
            let into = URL.cachesDirectory.appending(path: "shared-replays", directoryHint: .isDirectory)
            do {
                return try GameFiles.copySavedReplay(from: folder, file: file, into: into)
            } catch {
                Self.log.error("Copying a replay to share failed: \(error.localizedDescription, privacy: .private)")
                return nil
            }
        }
    }
}
