import Testing

@testable import MudletCore

// When the Sound button shows and what its tap asks the engine for: Android's SoundButtonTest and
// ProfileSession.toggleAllSoundsMuted
@Suite struct SoundButtonTests {
    @Test func itShowsOnceASoundPlayedOrWhileAMuteIsOn() {
        #expect(!Sounds().buttonShown, "nothing played since the profile loaded")
        #expect(Sounds(played: true).buttonShown)
        #expect(Sounds(scriptsMuted: true).buttonShown, "a mute can always be undone")
        #expect(Sounds(gameMuted: true).buttonShown)
    }

    @Test func itIsOnOnlyWhileBothMutesAre() {
        #expect(Sounds(scriptsMuted: true, gameMuted: true).allMuted)
        #expect(!Sounds(scriptsMuted: true).allMuted)
        #expect(!Sounds(gameMuted: true).allMuted)
    }

    @Test func aTapTurnsBothOffWhenBothAreOnElseBothOn() {
        let on: [String: Variant] = ["muteMediaAPI": .bool(true), "muteMediaGame": .bool(true)]
        let off: [String: Variant] = ["muteMediaAPI": .bool(false), "muteMediaGame": .bool(false)]
        #expect(Sounds(played: true).muteAllSettings == on)
        #expect(Sounds(scriptsMuted: true).muteAllSettings == on, "one mute on turns the other on too")
        #expect(Sounds(scriptsMuted: true, gameMuted: true).muteAllSettings == off)
        #expect(Sounds(scriptsMuted: true, gameMuted: true).toggledAll == Sounds(), "played is the engine's to say")
        #expect(Sounds(played: true).toggledAll == Sounds(played: true, scriptsMuted: true, gameMuted: true))
    }
}
