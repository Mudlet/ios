import MudletCore
import Testing

// What the colour dialog previews each colour against, as Android's
@Suite struct ColourPreviewTests {
    func seen(_ setting: Setting<Int>) -> (String, Bool) {
        let preview = ColourPreview.of(setting)
        return (preview.other.key, preview.isBackground)
    }

    @Test func aBackgroundIsSeenUnderItsText() {
        #expect(seen(AppSetting.backgroundColour) == ("foregroundColor", true))
        #expect(seen(AppSetting.commandBackgroundColour) == ("commandForegroundColor", true))
        #expect(seen(AppSetting.mapBackgroundColour) == ("mapLinkColor", true))
    }

    @Test func textIsSeenOnItsBackground() {
        #expect(seen(AppSetting.foregroundColour) == ("backgroundColor", false))
        #expect(seen(AppSetting.commandForegroundColour) == ("commandBackgroundColor", false))
        for ansi in AppSetting.ansiColours {
            #expect(seen(ansi) == ("backgroundColor", false))
        }
    }

    @Test func theMapsColoursAreSeenOnTheMapsBackground() {
        for colour in [AppSetting.playerRoomOuterColour, AppSetting.playerRoomInnerColour, AppSetting.mapLinkColour]
            + AppSetting.mapAnsiColours
        {
            #expect(seen(colour) == ("mapBackgroundColor", false))
        }
    }

    @Test func thePreviewDrawsTheTextOnTheBackground() {
        let text = ColourPreview.of(AppSetting.foregroundColour).colours(rgb: 0xC0C0C0, otherRgb: 0x000000)
        #expect(text.text == 0xC0C0C0 && text.background == 0x000000)
        let background = ColourPreview.of(AppSetting.backgroundColour).colours(rgb: 0x000000, otherRgb: 0xC0C0C0)
        #expect(background.text == 0xC0C0C0 && background.background == 0x000000)
    }
}
