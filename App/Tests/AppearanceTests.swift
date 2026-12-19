import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

// The app's look: its tint is Mudlet's sandstone, the colour dialog names what it offers, and the language list is
// the app's own languages
@MainActor struct AppearanceTests {
    // The asset catalog holds the tint, for the system to draw with too; MudletColourScheme's tests hold its contrast
    @Test func theTintIsTheSchemesPrimaryInLightAndDarkAndWithIncreasedContrast() throws {
        let accent = try #require(UIColor(named: "AccentColor", in: .main, compatibleWith: nil))
        let schemes: [(UIUserInterfaceStyle, MudletColourScheme)] = [(.light, .light), (.dark, .dark)]
        for (style, scheme) in schemes {
            let tints: [(UIAccessibilityContrast, Int)] = [
                (.normal, scheme.primary), (.high, scheme.increasedContrastPrimary),
            ]
            for (contrast, expected) in tints {
                let traits = UITraitCollection { traits in
                    traits.userInterfaceStyle = style
                    traits.accessibilityContrast = contrast
                }
                let resolved = accent.resolvedColor(with: traits)
                #expect(
                    SettingsBinding.rgb(Color(uiColor: resolved)) == expected, "\(style.rawValue) \(contrast.rawValue)")
            }
        }
    }

    @Test func eachQuickPickIsNamedAndMudletsDefaultSaysSo() {
        for setting in AppSetting.colours + AppSetting.mapColours {
            let picks = ColourDialogPicks.picks(mudlets: setting.mudletDefault)
            #expect(picks.contains(setting.mudletDefault), "\(setting.key)")
            #expect(Set(picks).count == picks.count, "\(setting.key)")
        }
        #expect(ColourDialogPicks.description(of: 0x404040, mudlets: 0) == "Dark grey")
        #expect(
            ColourDialogPicks.description(of: 0xC0C0C0, mudlets: 0xC0C0C0)
                == "White, Mudlet's default")
        // Mudlet's 0x717100 for commands is none of the palette's: it is offered first, by that name alone
        #expect(ColourDialogPicks.picks(mudlets: 0x717100).first == 0x717100)
        #expect(ColourDialogPicks.description(of: 0x717100, mudlets: 0x717100) == "Mudlet's default")
    }

    // A colour the palette has no name for is never called Mudlet's default when it is not
    @Test func aNamelessPickIsReadAsItsHex() {
        let palette: [(rgb: Int, name: LocalizedStringResource?)] = [(rgb: 0x123456, name: nil)]
        #expect(ColourDialogPicks.description(of: 0x123456, mudlets: 0, palette: palette) == "#123456")
        #expect(ColourDialogPicks.description(of: 0x123456, mudlets: 0x123456, palette: palette) == "Mudlet's default")
    }

    @Test func theLanguagesAreTheBundlesAndTheOneShownIsAmongThem() throws {
        let languages = AppLanguageList.languages
        #expect(languages.map(\.tag).contains("en"))
        #expect(!languages.map(\.tag).contains("Base"))
        let current = try #require(AppLanguageList.current)
        #expect(languages.contains(current))
    }

    @Test func eachLanguagesNameIsMarkedAsInThatLanguageForVoiceOver() {
        for language in AppLanguageList.languages {
            let marked = language.inItself
            #expect(String(marked.characters) == language.name)
            #expect(marked.runs.allSatisfy { $0.languageIdentifier == language.tag }, "\(language.tag)")
        }
    }
}
