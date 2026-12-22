import MudletCore
import Testing

// The settings screen's rows as data: which page each setting is on, their ids and order, and what a number row's
// range and steps are
@MainActor @Suite struct SettingsCatalogueTests {
    @Test func eachOfMudletsSettingsIsOnExactlyOneGamePage() {
        let onGamePages = SettingsCatalogue.rows.filter(\.page.forGame).compactMap(\.setting?.key)
        #expect(Set(onGamePages).count == onGamePages.count)
        #expect(Set(onGamePages) == Set(AppSetting.mudletSettings.map(\.key)))
    }

    @Test func theAppsOwnSettingsAreOnTheAppPagesButThoseKnowinglyLeftOut() {
        let onAppPages = SettingsCatalogue.rows.filter { !$0.page.forGame }.compactMap(\.setting?.key)
        let own = AppSetting.all.filter { !$0.isMudlet }.map(\.key)
        let leftOut = SettingsCatalogue.leftOut.map(\.key)
        #expect(leftOut == ["screenReaderOffered"])
        #expect(Set(onAppPages).count == onAppPages.count)
        #expect(Set(onAppPages) == Set(own).subtracting(leftOut))
    }

    @Test func aGamePageHoldsOnlyMudletsSettingsAndActions() {
        for row in SettingsCatalogue.rows {
            // A row with no setting is an action on the game, but for the app's language
            let isMudlets = if case .appLanguage = row.kind { false } else { row.setting?.isMudlet ?? true }
            #expect(row.page.forGame == isMudlets, "\(row.id)")
        }
    }

    @Test func idsAreUniqueAndTheSettingsKeysOrAndroidsActionKeys() {
        let ids = SettingsCatalogue.rows.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(!ids.contains(""))
        #expect(SettingsCatalogue.row("clearBorders")?.page == .display)
        #expect(SettingsCatalogue.row("clearStoredMedia")?.page == .security)
        #expect(SettingsCatalogue.row("consoleBufferSize")?.setting?.key == "consoleBufferSize")
    }

    // First on Appearance, as Android's, under Android's key; iOS keeps the choice, not the app
    @Test func theAppsLanguageLeadsAppearance() throws {
        let first = try #require(SettingsPage.appearance.rows(inGame: false).first)
        #expect(first.id == "appLanguage")
        #expect(first.setting == nil)
    }

    @Test func aPageKeepsAndroidsOrder() {
        #expect(
            SettingsPage.display.rows(inGame: true).map(\.id) == [
                "consoleBufferSize", "useMaxConsoleBufferSize", "enableOSC8Hyperlinks", "alertOnNewData",
                "borderTop", "borderBottom", "borderLeft", "borderRight", "clearBorders", "undoServerWrap",
                "undoServerWrapWidth",
            ])
        #expect(
            SettingsPage.input.rows(inGame: false).map(\.id) == [
                "showSentText", "inputLineStrictUnixEndings", "autoClearInputLine", "commandSeparator",
                "highlightHistory", "disablePasswordMasking", "runAllKeyMatches",
            ])
        #expect(SettingsPage.colours.rows(inGame: false).count == 1 + 4 + 16)
    }

    @Test func newGamesLackTheGameOnlyRowsAndTheSharedPages() {
        #expect(
            SettingsPage.display.rows(inGame: false).map(\.id) == [
                "consoleBufferSize", "useMaxConsoleBufferSize", "enableOSC8Hyperlinks", "alertOnNewData",
                "undoServerWrap", "undoServerWrapWidth",
            ])
        #expect(SettingsPage.security.rows(inGame: false).allSatisfy { $0.id != "clearStoredMedia" })
        #expect(!SettingsPage.newGamePages.contains(.sound))
        #expect(SettingsPage.gamePages.contains(.sound))
        #expect(SettingsPage.appPages == [.appearance, .screenReader, .notifications])
        #expect(SettingsPage.allCases.allSatisfy { !$0.rows(inGame: true).isEmpty })
    }

    @Test func aNumberRowsRangeIsItsSettings() {
        for row in SettingsCatalogue.rows {
            switch row.kind {
            case let .number(setting, slider):
                #expect(setting.normalised(slider.range.lowerBound - 1) == slider.range.lowerBound, "\(row.id)")
                #expect(setting.normalised(slider.range.upperBound + 1) == slider.range.upperBound, "\(row.id)")
                #expect(slider.range.contains(setting.defaultValue), "\(row.id)")
            case let .typedNumber(setting, range):
                #expect(setting.normalised(range.lowerBound - 1) == range.lowerBound, "\(row.id)")
                #expect(setting.normalised(range.upperBound + 1) == range.upperBound, "\(row.id)")
            default:
                break
            }
        }
    }

    @Test func aStepGoesToTheNextMultipleWithinTheRange() throws {
        guard case let .number(_, slider) = try #require(SettingsCatalogue.row("consoleBufferSize")).kind else {
            Issue.record("the scrollback length is not a number row")
            return
        }
        #expect(slider.heldAtMostBy?.key == "useMaxConsoleBufferSize")
        #expect(slider.more(than: 10_500) == 11_000)
        #expect(slider.less(than: 10_500) == 10_000)
        #expect(slider.less(than: 10_000) == 9_000)
        #expect(slider.less(than: 900) == 100)
        #expect(slider.less(than: slider.range.upperBound) == slider.range.upperBound - slider.step)
        #expect(slider.range.upperBound % slider.step == 0)
    }

    @Test func aRowShowsOnlyWhileWhatItNeedsHolds() throws {
        let settings = AppSettings(store: MemorySettingsStore())
        let width = try #require(SettingsCatalogue.row("undoServerWrapWidth"))
        let logName = try #require(SettingsCatalogue.row("logFileName"))
        #expect(!width.isShown(with: settings))
        #expect(!logName.isShown(with: settings))
        settings[AppSetting.undoWrap] = true
        settings[AppSetting.logNameFormat] = .named
        #expect(width.isShown(with: settings))
        #expect(logName.isShown(with: settings))
    }

    @Test func aChoiceRowListsItsOptions() throws {
        guard case let .choice(setting) = try #require(SettingsCatalogue.row("blankLinesBehaviour")).kind else {
            Issue.record("blank lines is not a choice row")
            return
        }
        #expect(setting.choiceValues == ["SHOW", "HIDE", "SPACE"])
    }

    // Android's Experimental row, last on Appearance; a design iOS has not got yet is not offered
    @Test func theScriptEditorDesignIsLastOnAppearanceWithTheDesignsIOSHas() throws {
        let row = try #require(SettingsCatalogue.rows.last { $0.page == .appearance })
        #expect(row.id == "scriptEditorDesign")
        #expect(row.experimental)
        guard case let .choice(setting) = row.kind else {
            Issue.record("the script editor's design is not a choice row")
            return
        }
        #expect(setting.choiceValues == ["CURRENT", "WORKBENCH", "ONE_PAGE"])
    }

    @Test func theLibraryOpensAsTheCurrentDesignForOneIOSHasNotGot() {
        #expect(ScriptEditorDesign.current.inUse == .current)
        #expect(ScriptEditorDesign.workbench.inUse == .workbench)
        #expect(ScriptEditorDesign.onePage.inUse == .onePage)
        #expect(ScriptEditorDesign.recipes.inUse == .current)
        #expect(BlankLines.hide.inUse == .hide, "another setting's options are each offered")
    }

    @Test func aLogsNameHasNoPathSeparator() {
        #expect(logFileNameRefused("a/b"))
        #expect(logFileNameRefused("a\\b"))
        #expect(!logFileNameRefused("my log"))
        #expect(logFileExtension(html: true) == ".html")
        #expect(logFileExtension(html: false) == ".txt")
    }
}
