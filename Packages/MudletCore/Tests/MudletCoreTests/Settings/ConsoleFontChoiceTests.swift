import MudletCore
import Testing

// The font the game's text is drawn in: the ids stored for it, and which a script's window gets
@MainActor @Suite struct ConsoleFontChoiceTests {
    @Test func theStoredIdsAreAndroids() {
        // Players' devices keep them: a rename here needs a migration
        let stored: [(ConsoleFontChoice, String)] = [
            (.device, "device"), (.bitstreamVeraSansMono, "bitstreamVeraSansMono"), (.ubuntuMono, "ubuntuMono"),
            (.added("0123456789abcdef"), "added:0123456789abcdef"),
        ]
        for (choice, id) in stored {
            #expect(choice.id == id)
            #expect(ConsoleFontChoice(id: id) == choice)
        }
        #expect(ConsoleFontChoice(id: "comicSans") == nil)
        #expect(ConsoleFontChoice(id: "") == nil)
    }

    @Test func theDevicesFontIsTheChoiceUntilThePlayerMakesAnother() {
        let settings = AppSettings(store: MemorySettingsStore())
        #expect(settings[AppSetting.consoleFont] == ConsoleFontChoice.device.id)
        #expect(!AppSetting.consoleFont.isMudlet)
    }

    // After the text's size, as Android's page has it
    @Test func itsRowFollowsTheTextSize() {
        let ids = SettingsPage.appearance.rows(inGame: false).map(\.id)
        #expect(Array(ids.prefix(3)) == ["appLanguage", "textSizeSp", "consoleFont"])
    }

    @Test func aScriptsWindowIsDrawnInMudletsFontsOfItsName() {
        #expect(ConsoleFontChoice.forWindow("Ubuntu Mono", chosen: .device) == .ubuntuMono)
        #expect(ConsoleFontChoice.forWindow("ubuntu mono", chosen: .bitstreamVeraSansMono) == .ubuntuMono)
        // What the engine reports for a window no script gave a font
        #expect(ConsoleFontChoice.forWindow("Bitstream Vera Sans Mono", chosen: .device) == nil)
        #expect(ConsoleFontChoice.forWindow("Bitstream Vera Sans Mono", chosen: .ubuntuMono) == nil)
        #expect(
            ConsoleFontChoice.forWindow("Bitstream Vera Sans Mono", chosen: .bitstreamVeraSansMono)
                == .bitstreamVeraSansMono)
        // The proportional ones Mudlet has are not carried
        #expect(ConsoleFontChoice.forWindow("Ubuntu", chosen: .ubuntuMono) == nil)
        #expect(ConsoleFontChoice.forWindow("Bitstream Vera Sans", chosen: .bitstreamVeraSansMono) == nil)
    }
}
