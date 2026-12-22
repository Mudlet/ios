import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

// The settings screens: every row of the catalogue has the app's words, and a control changes the value its owner
// keeps
@MainActor struct SettingsTests {
    @Test func eachRowHasALabelAndKeywords() {
        for row in SettingsCatalogue.rows {
            #expect(SettingsText.label(row.id) != nil, "\(row.id)")
            #expect(SettingsText.keywords(row.id) != nil, "\(row.id)")
            if case .choice(let setting) = row.kind {
                for choice in setting.choiceValues {
                    #expect(SettingsText.choiceLabel(row.id, choice) != nil, "\(row.id) \(choice)")
                }
            }
            if case .number = row.kind {
                #expect(SettingsText.value(row.id, 1) != nil, "\(row.id)")
            }
        }
        for name in SettingsCatalogue.serverEncodings {
            #expect(SettingsText.encoding(name) != nil, "\(name)")
        }
        #expect(String(localized: SettingsText.label("consoleBufferSize") ?? .settingsTitle) == "Scrollback length")
    }

    @Test func aToggleThroughTheAppOwnerStoresTheValue() {
        let store = MemorySettingsStore()
        let settings = AppSettings(store: store)
        let binding = SettingsBinding.value(AppSetting.mapBehindText, of: settings) {
            Issue.record("refused: \($0)")
        }
        #expect(binding.wrappedValue == false)
        binding.wrappedValue = true
        #expect(settings[AppSetting.mapBehindText])
        #expect(store.values["mapBehindText"] as? Bool == true)
    }

    @Test func aColourKeepsItsRgbThroughAColor() {
        for rgb in [0x000000, 0xFFFFFF, 0x717100, 0xC0C0C0, 0x0000FF] {
            #expect(SettingsBinding.rgb(SettingsBinding.colour(rgb)) == rgb)
        }
    }

    @Test func searchFindsEachWordWhateverItsCaseAndAccents() {
        #expect(SettingsSearch.matches("scroll LINES", ["Scrollback length", "lines, memory"]))
        #expect(SettingsSearch.matches("ecran", ["Écran"]))
        #expect(!SettingsSearch.matches("scroll colour", ["Scrollback length"]))
        #expect(!SettingsSearch.matches("  ", ["Scrollback length"]))
        let row = SettingsCatalogue.row("blankLinesBehaviour")
        #expect(row.map { SettingsSearch.matches("replace space", SettingsSearch.texts(of: $0)) } == true)
    }

    @Test func searchFindsTheLanguageByALanguagesName() throws {
        let row = try #require(SettingsCatalogue.row("appLanguage"))
        #expect(SettingsSearch.matches("deutsch", SettingsSearch.texts(of: row)))
        #expect(SettingsSearch.matches("german", SettingsSearch.texts(of: row)))
    }

    @Test func aGameClearsItsStoredMediaInMudlet() throws {
        let engine = FakeEngine()
        let game = ProfileSettings(name: "Achaea", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        #expect(game.offers(.clearStoredMedia))
        try game.perform(.clearStoredMedia)
        let lua = try #require(engine.luaRun.last)
        #expect(lua.contains("purgeMediaCache()"))
        #expect(lua.contains("The stored media files for this profile have been cleared."))
        #expect(lua.contains("Could not clear the stored media: "))
        #expect(lua.contains(".. tostring(reason) .."), "Mudlet's reason goes where the message has it")
    }

    @Test func aGamesStoredMediaIsNotSaidClearedByAnEngineThatHasStopped() {
        let engine = FakeEngine()
        engine.luaReaches = false
        let game = ProfileSettings(name: "Achaea", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        #expect(throws: EngineRefusal.self) { try game.perform(.clearStoredMedia) }
    }

    @Test func aGamesValuesAreReadAgainAsTheyAreShown() throws {
        let engine = FakeEngine()
        engine.configValues = [AppSetting.readNewText.key: .bool(true)]
        let game = ProfileSettings(name: "Achaea", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        game.reread()
        // A script's setConfig()
        engine.configValues[AppSetting.readNewText.key] = .bool(false)
        #expect(game.value(AppSetting.readNewText))
        // Not as a profile loads, which the engine's answer would wait for
        game.answersAtOnce = { false }
        game.reread()
        #expect(game.value(AppSetting.readNewText))
        game.answersAtOnce = { true }
        game.reread()
        #expect(!game.value(AppSetting.readNewText))
    }

    @Test func anExperimentalRowSaysSoToVoiceOver() {
        let row = SettingsCatalogue.row("undoServerWrap")
        #expect(row?.experimental == true)
        #expect(row.map { SettingsRowLabel.spoken($0) } == "Undo the game's own wrapping, experimental")
        let plain = SettingsCatalogue.row("consoleBufferSize")
        #expect(plain.map { SettingsRowLabel.spoken($0) } == "Scrollback length")
    }

    @Test func aTypedNumberRefusedSaysWhyInItsValue() {
        #expect(SettingsTyped.wholeNumber(" 12 ", in: 0...100) == 12)
        #expect(SettingsTyped.wholeNumber("101", in: 0...100) == nil)
        #expect(SettingsTyped.wholeNumber("1.5", in: 0...100) == nil)
        #expect(SettingsTyped.spokenValue("101", refusal: nil) == "101")
        #expect(
            SettingsTyped.spokenValue("101", refusal: "A whole number from 0 to 100")
                == "101, A whole number from 0 to 100")
        #expect(
            SettingsTyped.spokenValue("", refusal: "A whole number from 0 to 100") == "A whole number from 0 to 100")
    }

    @Test func aRefusedFieldSaysSoOnlyAsTheFocusLeaves() {
        #expect(SettingsTyped.announcesNotKept(.unfocused, draft: "a/b", announced: nil))
        #expect(SettingsTyped.announcesNotKept(.submitted, draft: "a/b", announced: nil))
        #expect(!SettingsTyped.announcesNotKept(.gone, draft: "a/b", announced: nil), "scrolled off")
        #expect(!SettingsTyped.announcesNotKept(.unfocused, draft: "a/b", announced: "a/b"), "said on return")
        #expect(SettingsTyped.announcesNotKept(.unfocused, draft: "c/d", announced: "a/b"))
    }

    @Test func settingsOpenedAtAGamesRowShowItsPageOverTheList() throws {
        let first = SettingsDestination(section: "app", page: .appearance)
        let opening = SettingsDestination(game: "Fake", row: try #require(SettingsCatalogue.row("sslIgnoreAll")))
        #expect(opening == SettingsDestination(section: "game:Fake", page: .security, highlight: "sslIgnoreAll"))
        let navigation = SettingsNavigation(opening: opening)
        #expect(navigation.path == [opening], "pushed at compact width, so Back goes to the list")
        #expect(navigation.selection(default: first) == opening, "beside the list at regular width")
    }

    @Test func thePageChosenOutlivesAChangeOfWidth() {
        let first = SettingsDestination(section: "new", page: .display)
        let found = SettingsDestination(section: "app", page: .appearance, highlight: "textSizeSp")
        var navigation = SettingsNavigation()
        #expect(navigation.selection(default: first) == first)
        #expect(navigation.path.isEmpty, "regular width's first page, not pushed for compact")
        navigation.select(found)
        #expect(navigation.path == [found], "pushed when narrowed")
        navigation.path.append(first)
        #expect(navigation.selection(default: nil) == first, "the page on top, chosen when widened")
        navigation.select(nil)
        #expect(navigation.path.isEmpty)
    }

    @Test func theScreenReaderQuestionIsAskedOnceAndOnlyWithVoiceOver() {
        let app = AppSettings(store: MemorySettingsStore())
        #expect(!ScreenReaderOffer.shows(voiceOver: false, settings: app))
        #expect(ScreenReaderOffer.shows(voiceOver: true, settings: app))
        app.set(AppSetting.advertiseScreenReader, true)
        let engine = FakeEngine()
        engine.configValues[AppSetting.advertiseScreenReader.key] = .bool(true)
        let open = ProfileSettings(name: "Fake", engine: engine, app: app)
        ScreenReaderOffer.answer(false, settings: app, open: [open])
        #expect(!ScreenReaderOffer.shows(voiceOver: true, settings: app))
        #expect(!app[AppSetting.advertiseScreenReader], "the answer, over what Settings had")
        #expect(engine.configValues[AppSetting.advertiseScreenReader.key] == .bool(false))
    }

    @Test func tellingGamesIsTheSettingForTheGamesToComeAndEachOpenNow() {
        let app = AppSettings(store: MemorySettingsStore())
        let engine = FakeEngine()
        // The fake engine takes only a key it holds, as Mudlet's setConfig() does
        engine.configValues[AppSetting.advertiseScreenReader.key] = .bool(false)
        let open = ProfileSettings(name: "Fake", engine: engine, app: app)
        ScreenReaderOffer.answer(true, settings: app, open: [open])
        #expect(app[AppSetting.advertiseScreenReader])
        #expect(engine.configValues[AppSetting.advertiseScreenReader.key] == .bool(true))
        #expect(app[AppSetting.screenReaderOffered])
    }
}
