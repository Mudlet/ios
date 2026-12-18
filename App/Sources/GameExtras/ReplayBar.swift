import MudletCore
import SwiftUI

/// Desktop Mudlet's replay toolbar, while a replay plays: its speed, which VoiceOver reads as it changes, and pause or
/// resume (`onPaused`), slower and faster (`onFaster`) and stop (`onStop`). It shows only what the engine says.
struct ReplayBar: View {
    /// The fastest desktop's replay plays, in times its recorded pace
    static let fastest = 1024

    let replay: Replay
    let onPaused: (Bool) -> Void
    let onFaster: (Bool) -> Void
    let onStop: () -> Void

    var body: some View {
        HStack {
            Text(
                replay.paused ? LocalizedStringResource.replayBarPaused(replay.speed) : .replayBarPlaying(replay.speed)
            )
            .font(.callout.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.updatesFrequently)
            Group {
                button(replay.paused ? "play.fill" : "pause.fill", replay.paused ? .replayResume : .replayPause) {
                    onPaused(!replay.paused)
                }
                button("backward.fill", .replaySlower) { onFaster(false) }
                    .disabled(replay.speed <= 1)
                button("forward.fill", .replayFaster) { onFaster(true) }
                    .disabled(replay.speed >= Self.fastest)
                button("stop.fill", .replayStop, action: onStop)
            }
            .labelStyle(.iconTarget)
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading)
        .background(.thinMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("replayBar")
    }

    private func button(_ symbol: String, _ label: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(label)
            } icon: {
                Image(systemName: symbol)
            }
        }
    }
}
