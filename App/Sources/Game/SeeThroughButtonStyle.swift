import MudletCore
import SwiftUI

/// The jump-to-newest button over the game's text (Android's `JumpToNewest`): at rest its accent fill lets the text
/// under it show through, and pressed, under a pointer, with the keyboard's focus, while VoiceOver runs or with Reduce
/// Transparency it is opaque (`SeeThrough`). Its outline and label keep their full colour either way, the label inside a
/// halo of the fill's own colour, so the game's text never touches its letters. No shadow: it would show through the
/// fill as a smudge, and the outline marks the edge instead.
// SwiftUI's: MudletCore has a ButtonStyle of its own, for the scripts' button bars
struct SeeThroughButtonStyle: SwiftUI.ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SeeThroughButton(configuration: configuration)
    }
}

private struct SeeThroughButton: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        let alpha = SeeThrough.alpha(
            engaged: configuration.isPressed || hovered || focused, voiceOver: voiceOver,
            reduceTransparency: reduceTransparency, resting: SeeThrough.jumpResting)
        let ink = colorScheme == .dark ? Color.black : Color.white
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(ink)
            // A halo of three tight shadows, as SwiftUI cannot stroke text: each widens the last
            .shadow(color: .accentColor, radius: 1)
            .shadow(color: .accentColor, radius: 1)
            .shadow(color: .accentColor, radius: 1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(alpha), in: Capsule())
            .overlay(Capsule().strokeBorder(ink, lineWidth: 1))
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.25), value: alpha)
    }
}
