import Foundation
import MudletCore
import Testing

// The app's settings: the names they are stored by, what a player who never chose has, what is stored and read back,
// and each as Mudlet's getConfig() and setConfig() have it
@MainActor @Suite struct AppSettingsTests {
    let store = MemorySettingsStore()

    @Test func theStoredNamesAreAndroidsAndUnchanged() {
        // Players' devices keep them: a rename here needs a migration. Android's, but for its wallpaper colours and test
        // builds, which iOS has not
        let keys = AppSetting.all.map(\.key)
        #expect(Set(keys).count == keys.count)
        #expect(
            keys.sorted() == [
                "acceptServerGUI", "acceptServerMedia", "advertiseScreenReader", "alertOnNewData",
                "announceIncomingText", "ansiBlack", "ansiBlue", "ansiCyan", "ansiGreen", "ansiLightBlack",
                "ansiLightBlue", "ansiLightCyan", "ansiLightGreen", "ansiLightMagenta", "ansiLightRed",
                "ansiLightWhite", "ansiLightYellow", "ansiMagenta", "ansiRed", "ansiWhite", "ansiYellow",
                "askTlsAvailable", "autoClearInputLine", "backgroundColor", "blankLinesBehaviour", "borderBottom",
                "borderLeft", "borderRight", "borderTop", "caretShortcut", "commandBackgroundColor",
                "commandForegroundColor", "commandSeparator", "consoleBufferSize", "consoleFont",
                "disablePasswordMasking",
                "echoLuaErrors", "enableBlinkText", "enableCHARSET", "enableClosedCaption", "enableGMCP", "enableMNES",
                "enableMSDP", "enableMSP", "enableMSSP", "enableMTTS", "enableMXP", "enableNAWS", "enableNEWENVIRON",
                "enableOSC8Hyperlinks",
                "fixUnnecessaryLinebreaks", "foregroundColor", "highlightHistory", "inputLineStrictUnixEndings",
                "lazyCaptureGlobals", "logFileName", "logFileNameFormat", "logInHTML", "logTimestamps",
                "mapAnsiBlack", "mapAnsiBlue", "mapAnsiCyan", "mapAnsiGreen", "mapAnsiLightBlack", "mapAnsiLightBlue",
                "mapAnsiLightCyan", "mapAnsiLightGreen", "mapAnsiLightMagenta", "mapAnsiLightRed", "mapAnsiLightWhite",
                "mapAnsiLightYellow", "mapAnsiMagenta", "mapAnsiRed", "mapAnsiWhite", "mapAnsiYellow",
                "mapBackgroundColor", "mapBehindText", "mapBesideText", "mapExitSize", "mapGridColor", "mapInCorner",
                "mapLargeAreaExitArrows", "mapLinkColor", "mapLowerLevelColor", "mapPlayerRoomInnerColor",
                "mapPlayerRoomInnerDiameter", "mapPlayerRoomOuterColor", "mapPlayerRoomOuterDiameter",
                "mapPlayerRoomStyle", "mapRoomBorderColor", "mapRoomBorderSize", "mapRoomCollisionBorderColor",
                "mapRoomSize", "mapShowRoomBorders", "mapUpperLevelColor", "movementPad", "movementPadDesign",
                "movementPadOverText", "movementPadSide", "muteMediaAPI", "muteMediaGame", "notificationGameText",
                "runAllKeyMatches", "screenReaderOffered", "scriptEditorDesign", "scriptSpeechThroughTalkBack",
                "serverEncoding",
                "serverMayRedefineColors", "showSentText", "specialForceCompressionOff", "specialForceGAOff",
                "specialForceMXPProcessorOn", "sslIgnoreAll", "sslIgnoreExpired", "sslIgnoreSelfSigned", "textSizeSp",
                "undoServerWrap", "undoServerWrapWidth", "useMaxConsoleBufferSize", "versionInTTYPE",
            ])
        #expect(AppSettings.gamesAwaitingDefaultsKey == "gamesAwaitingDefaults")
        #expect(BlankLines.allCases.map(\.rawValue) == ["SHOW", "HIDE", "SPACE"])
        #expect(CaretKey.allCases.map(\.rawValue) == ["NONE", "TAB", "CTRL_TAB", "F6"])
        #expect(SentText.allCases.map(\.rawValue) == ["SCRIPT", "ALWAYS", "NEVER"])
        #expect(
            PlayerRoomStyle.allCases.map(\.rawValue) == ["ORIGINAL", "RED_RING", "BLUE_YELLOW_RING", "CUSTOM_RING"])
        #expect(MovementPadSide.allCases.map(\.rawValue) == ["LEFT", "RIGHT"])
        #expect(MovementPadDesign.allCases.map(\.rawValue) == ["CURRENT", "THUMB", "SWIPE", "EXITS"])
        #expect(ScriptEditorDesign.allCases.map(\.rawValue) == ["CURRENT", "WORKBENCH", "ONE_PAGE", "RECIPES"])
        #expect(LogNameFormat.allCases.map(\.rawValue) == ["DATE_AND_TIME", "DATE_T_TIME", "DAY", "MONTH", "NAMED"])
    }

    @Test func aPlayerWhoNeverChoseHasTheDefaultsAndNothingIsStored() {
        let settings = AppSettings(store: store)
        #expect(settings[AppSetting.mapBehindText] == false)
        #expect(settings[AppSetting.movementPadOverText] == true)
        #expect(settings[AppSetting.textSize] == 14)
        #expect(settings[AppSetting.scriptEditorDesign] == .current)
        settings[AppSetting.movementPadOverText] = true
        #expect(store.values.isEmpty)
    }

    @Test func whatIsChangedIsStoredAndReadBackAsTheAppStarts() {
        let settings = AppSettings(store: store)
        settings[AppSetting.movementPadOverText] = false
        settings[AppSetting.textSize] = 20
        settings[AppSetting.blankLines] = .space
        settings[AppSetting.commandSeparator] = ""
        settings[AppSetting.foregroundColour] = 0x123456
        #expect(store.values["movementPadOverText"] as? Bool == false)
        #expect(store.values["blankLinesBehaviour"] as? String == "SPACE")

        let again = AppSettings(store: store)
        #expect(again[AppSetting.movementPadOverText] == false)
        #expect(again[AppSetting.textSize] == 20)
        #expect(again[AppSetting.blankLines] == .space)
        #expect(again[AppSetting.commandSeparator] == "")
        #expect(again[AppSetting.foregroundColour] == 0x123456)
    }

    @Test func userDefaultsKeepsEachKindOfValue() throws {
        let suite = "org.mudlet.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(store: defaults)
        settings[AppSetting.mapInCorner] = false
        settings[AppSetting.consoleBufferSize] = 5000
        settings[AppSetting.caretKey] = .f6
        settings[AppSetting.serverEncoding] = "ISO 8859-1"
        settings.setAwaitsDefaults("Achaea", true)

        let again = AppSettings(store: defaults)
        #expect(again[AppSetting.mapInCorner] == false)
        #expect(again[AppSetting.consoleBufferSize] == 5000)
        #expect(again[AppSetting.caretKey] == .f6)
        #expect(again[AppSetting.serverEncoding] == "ISO 8859-1")
        #expect(again.awaitsDefaults("Achaea"))
    }

    @Test func aScrollbackLengthGoesNoHigherThanThisDeviceKeeps() {
        let most = ScrollbackBudget.maxLines(
            totalMemBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory), lowRamDevice: false)
        #expect(AppSetting.consoleBufferSize.normalised(Int.max) == most)
        #expect(AppSetting.consoleBufferSize.value(fromMudlet: .double(Double(most) + 1000)) == most)
        #expect(AppSetting.consoleBufferSize.normalised(1) == 100)
    }

    @Test func aValueIsKeptWithinWhatTheSettingTakes() {
        let settings = AppSettings(store: store)
        settings[AppSetting.textSize] = 99
        #expect(settings[AppSetting.textSize] == 32)
        settings[AppSetting.backgroundColour] = 0xFF11_2233
        #expect(settings[AppSetting.backgroundColour] == 0x112233)
        settings[AppSetting.serverEncoding] = "  "
        #expect(settings[AppSetting.serverEncoding] == "UTF-8")

        // What another version stored out of range, or of another kind, is read as the setting keeps it
        let odd = MemorySettingsStore(["textSizeSp": 2, "blankLinesBehaviour": "GONE", "mapInCorner": "yes"])
        let read = AppSettings(store: odd)
        #expect(read[AppSetting.textSize] == 6)
        #expect(read[AppSetting.blankLines] == .show)
        #expect(read[AppSetting.mapInCorner] == true)
    }

    @Test func eachIsAsMudletsGetConfigHasIt() {
        #expect(AppSetting.textSize.mudletValue(16) == .double(16))
        #expect(AppSetting.undoWrapWidth.value(fromMudlet: .double(1000)) == 500)
        #expect(AppSetting.undoWrapWidth.value(fromMudlet: .string("80")) == nil)
        #expect(AppSetting.foregroundColour.mudletValue(0xC0C0C0) == .string("#c0c0c0"))
        #expect(AppSetting.foregroundColour.mudletValue(0x0A) == .string("#00000a"))
        #expect(AppSetting.foregroundColour.value(fromMudlet: .string("#FFaa00")) == 0xFFAA00)
        #expect(AppSetting.foregroundColour.value(fromMudlet: .string("red")) == nil)
        #expect(AppSetting.foregroundColour.value(fromMudlet: .string("#12345g")) == nil)
        #expect(AppSetting.blankLines.mudletValue(.space) == .string("replacewithspace"))
        #expect(AppSetting.blankLines.value(fromMudlet: .string("hide")) == .hide)
        #expect(AppSetting.logNameFormat.value(fromMudlet: .string("yyyy-MM")) == .month)
        #expect(AppSetting.commandSeparator.value(fromMudlet: .string("")) == "")
        #expect(AppSetting.serverEncoding.value(fromMudlet: .string("")) == nil)
        // Mudlet keeps a map line's thickness as 50 over it, and its preferences turn it back with qRound
        #expect(AppSetting.mapExitSize.mudletValue(4) == .double(12.5))
        #expect(AppSetting.mapExitSize.value(fromMudlet: .double(12.5)) == 4)
        #expect(AppSetting.mapExitSize.value(fromMudlet: .double(3)) == 11)
        #expect(AppSetting.mapExitSize.value(fromMudlet: .double(0)) == nil)
        // A script may set any number: one past what an Int holds is the nearest end too
        #expect(AppSetting.borderTop.value(fromMudlet: .double(1e300)) == 1_000_000)
        #expect(AppSetting.borderTop.value(fromMudlet: .double(-1e300)) == -1_000_000)
        #expect(AppSetting.borderTop.value(fromMudlet: .double(.infinity)) == nil)
        #expect(AppSetting.mapExitSize.value(fromMudlet: .double(1e-320)) == 11)
    }

    @Test func theAppsOwnDefaultThatIsNotMudletsCountsAsTheGamesOwn() {
        let settings = AppSettings(store: store)
        let differing = AppSetting.mudletSettings.filter(settings.differsFromMudlets).map(\.key)
        #expect(differing == ["consoleBufferSize", "autoClearInputLine"])
        settings.setToMudletDefault(AppSetting.clearInputAfterSend)
        #expect(settings[AppSetting.clearInputAfterSend] == false)
        #expect(settings.mudletValue(of: AppSetting.consoleBufferSize) == .double(10_000))
    }

    @Test func theGamesAwaitingDefaultsAreKept() {
        let settings = AppSettings(store: store)
        settings.setAwaitsDefaults("Achaea", true)
        settings.setAwaitsDefaults("My game", true)
        settings.setAwaitsDefaults("Achaea", false)
        #expect(store.values["gamesAwaitingDefaults"] as? [String] == ["My game"])
        #expect(AppSettings(store: store).awaitsDefaults("My game"))
        #expect(!AppSettings(store: store).awaitsDefaults("Achaea"))
    }

    // As the movement pad's own menu hides it
    @Test func aValueStoredByAControlElsewhereIsReadAgain() {
        let settings = AppSettings(store: store)
        #expect(settings[AppSetting.movementPad])
        store.set(false, forKey: AppSetting.movementPad.key)
        settings.refresh()
        #expect(!settings[AppSetting.movementPad])
        settings.set(AppSetting.movementPad, true)
        #expect(store.values[AppSetting.movementPad.key] as? Bool == true)
    }
}
