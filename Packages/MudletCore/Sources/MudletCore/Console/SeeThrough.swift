/// The fill of a control drawn over the game's text (Android's `ui/game/SeeThrough.kt`): see-through at rest, so the
/// text under it shows, and opaque while the player is at it (pressed, under a pointer, with the keyboard's focus) or
/// while VoiceOver runs, which has no state of its own for its cursor on the control. iOS adds Reduce Transparency,
/// which asks for no see-through fill at all.
public enum SeeThrough {
    /// The jump-to-newest button's fill at rest, as on Android: four tenths of the game's text under it comes through,
    /// enough to read it by, and the button stays plain to see. A halo round the label, not the fill, keeps the label
    /// readable over that text.
    public static let jumpResting = 0.6

    /// The movement pad's fill at rest, over the text, as on Android: nine twentieths of the text under it comes
    /// through, a little more than through the jump-to-newest button
    public static let padResting = 0.55

    /// The fill's opacity, from `resting` (0 to 1) when the player is not at the control.
    public static func alpha(engaged: Bool, voiceOver: Bool, reduceTransparency: Bool, resting: Double) -> Double {
        engaged || voiceOver || reduceTransparency ? 1 : resting
    }
}
