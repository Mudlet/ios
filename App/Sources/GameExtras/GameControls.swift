import MudletCore
import SwiftUI
import UniformTypeIdentifiers

/// The game sheet's controls from desktop Mudlet's toolbar and the bar under its console, for the game in front: the
/// emergency stop, recording a replay and sharing it, playing one, and timestamps. Each switch follows what
/// the engine says (`scriptsStopped`, `recording`, `timeStamps`), not the tap, so a refused change never shows as made.
/// `onPlayReplay` gets a picked file copied where the engine reads it; it answers with a refusal's text, or nil.
/// `onShareReplay`, nil while there is no saved replay to share, copies the last one for the share sheet, nil if it
/// cannot.
struct GameControls: View {
    let scriptsStopped: Bool
    let recording: Bool
    let replayPlaying: Bool
    let timeStamps: Bool
    let onScriptsStopped: (Bool) -> Void
    let onRecording: (Bool) -> Void
    let onTimeStamps: (Bool) -> Void
    let onPlayReplay: (URL) -> String?
    let onShareReplay: (() -> URL?)?

    @State private var picking = false
    @State private var shared: URL?
    @State private var problem: LocalizedStringResource?

    var body: some View {
        let _ = StopProbe.log("body \(scriptsStopped)")
        Section {
            Toggle(isOn: Binding(get: { scriptsStopped }, set: { StopProbe.log("set \($0)"); onScriptsStopped($0) })) {
                Text(.gameEmergencyStop)
                // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
                Text(scriptsStopped ? LocalizedStringResource.gameEmergencyStopOn : .gameEmergencyStopOff)
                    .foregroundStyle(Color.primary)
            }
            Toggle(isOn: Binding(get: { recording }, set: { onRecording($0) })) {
                Text(.gameRecordReplay)
                Text(recording ? LocalizedStringResource.gameRecordReplayOn : .gameRecordReplayOff)
                    .foregroundStyle(Color.primary)
            }
            if let onShareReplay {
                Button {
                    shared = onShareReplay()
                    if shared == nil { problem = .gameShareReplayFailed }
                } label: {
                    Label {
                        Text(.gameShareReplay)
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .accessibilityIdentifier("shareReplay")
                // On the button, not the section: the section's file importer is a sheet too, and one view presents one
                .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
                    if let shared { ShareSheet(url: shared).staysForAGame(open: true, typed: true) }
                }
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
