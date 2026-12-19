import MudletCore
import SwiftUI
import UniformTypeIdentifiers

/// The game sheet's controls from desktop Mudlet's toolbar and the bar under its console, for the game in front: the
/// emergency stop, recording a replay, playing one, and timestamps. Each switch follows what
/// the engine says (`scriptsStopped`, `recording`, `timeStamps`), not the tap, so a refused change never shows as made.
/// `onPlayReplay` gets a picked file copied where the engine reads it; it answers with a refusal's text, or nil.
struct GameControls: View {
    let scriptsStopped: Bool
    let recording: Bool
    let replayPlaying: Bool
    let timeStamps: Bool
    let onScriptsStopped: (Bool) -> Void
    let onRecording: (Bool) -> Void
    let onTimeStamps: (Bool) -> Void
    let onPlayReplay: (URL) -> String?

    @State private var picking = false
    @State private var problem: LocalizedStringResource?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { scriptsStopped }, set: { onScriptsStopped($0) })) {
                Text(.gameEmergencyStop)
                // In the primary colour: the secondary one a switch's second line takes falls short of the contrast asked
                Text(scriptsStopped ? LocalizedStringResource.gameEmergencyStopOn : .gameEmergencyStopOff)
                    .foregroundStyle(.primary)
            }
            Toggle(isOn: Binding(get: { recording }, set: { onRecording($0) })) {
                Text(.gameRecordReplay)
                Text(recording ? LocalizedStringResource.gameRecordReplayOn : .gameRecordReplayOff)
                    .foregroundStyle(.primary)
            }
            if !replayPlaying {
                Button {
                    picking = true
                } label: {
                    Text(.gamePlayReplay)
                }
                .accessibilityIdentifier("playReplay")
            }
            Toggle(isOn: Binding(get: { timeStamps }, set: { onTimeStamps($0) })) {
                Text(.gameTimeStamps)
            }
        }
        // A replay has no type of its own: desktop Mudlet saves it as .dat
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            play(url)
        }
        .alert(
            Text(problem ?? .gamePlayReplayFailed),
            isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
        ) {
            Button(role: .cancel) {
                problem = nil
            } label: {
                Text(.gameOk)
            }
        }
    }

    private func play(_ picked: URL) {
        let granted = picked.startAccessingSecurityScopedResource()
        defer { if granted { picked.stopAccessingSecurityScopedResource() } }
        let folder = URL.cachesDirectory.appending(path: "played-replays", directoryHint: .isDirectory)
        guard let copy = try? GameFiles.copyPickedReplay(picked, into: folder) else {
            problem = .gamePlayReplayFailed
            return
        }
        if let refusal = onPlayReplay(copy) { problem = .gamePlayReplayRefused(refusal) }
    }
}

/// Desktop Mudlet's latency box under the game's address: the network's lag and the processing's, or the processing's
/// alone while the game marks no prompts with GA. VoiceOver spells it out.
struct LagText: View {
    let lag: Lag

    var body: some View {
        if let network = lag.network {
            Text(.gameLag(network, lag.processing))
                .accessibilityLabel(Text(.gameLagDescription(network, lag.processing)))
        } else {
            Text(.gameLagNoGa(lag.processing))
                .accessibilityLabel(Text(.gameLagNoGaDescription(lag.processing)))
        }
    }
}
