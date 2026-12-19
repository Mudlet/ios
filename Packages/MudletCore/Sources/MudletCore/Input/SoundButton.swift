/// Desktop Mudlet's toolbar Sound button, "Mute all media", as the game screen's bottom row has it
extension Sounds {
    /// The settings that hold the mutes, as Mudlet's profile keeps them
    public static let muteScriptsKey = "muteMediaAPI"
    public static let muteGameKey = "muteMediaGame"

    /// Once the game has played something since it loaded, or while either mute is on, so a mute can always be undone
    public var buttonShown: Bool { played || scriptsMuted || gameMuted }

    /// The button is on while both mutes are
    public var allMuted: Bool { scriptsMuted && gameMuted }

    /// What a tap asks setSettings for, as the desktop's does: both off when both are on, otherwise both on. Muted,
    /// Mudlet goes on playing silently, so music is heard again from where it has got to.
    public var muteAllSettings: [String: Variant] {
        let mute = !allMuted
        return [Self.muteScriptsKey: .bool(mute), Self.muteGameKey: .bool(mute)]
    }

    /// The mutes once the engine has taken the tap's settings
    public var toggledAll: Sounds {
        let mute = !allMuted
        return Sounds(played: played, scriptsMuted: mute, gameMuted: mute)
    }
}
