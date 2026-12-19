import SwiftUI

/// Desktop Mudlet's toolbar Sound button: "Mute all media", on while `allMuted`, which `onToggle` turns. VoiceOver
/// reads its name and its state, and says the new state as it turns.
struct SoundButton: View {
    let allMuted: Bool
    let onToggle: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { allMuted }, set: { _ in onToggle() })) {
            Label {
                Text(.soundMuteAll)
            } icon: {
                Image(systemName: allMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
        }
        .toggleStyle(.button)
        .labelStyle(.iconTarget)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityIdentifier("soundButton")
    }
}
