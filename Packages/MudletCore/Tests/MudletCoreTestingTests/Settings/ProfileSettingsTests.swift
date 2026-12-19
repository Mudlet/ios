import Foundation
import MudletCore
import MudletCoreTesting
import Testing

// One game's own settings over the fake engine: a game added in the app given the app's values as it loads, read and
// changed as Mudlet keeps them, reset, and a change that waits for the next connection
@MainActor @Suite struct ProfileSettingsTests {
    let store = MemorySettingsStore()
    let app: AppSettings
    let engine = FakeEngine()
    let game: ProfileSettings

    init() {
        app = AppSettings(store: store)
        engine.configValues = Dictionary(
            uniqueKeysWithValues: AppSetting.mudletSettings.map { ($0.key, $0.mudletDefaultVariant) })
        game = ProfileSettings(name: "Achaea", engine: engine, app: app)
    }

    @Test func aGameAddedInTheAppIsGivenTheAppsValuesOnce() throws {
        app[AppSetting.gmcp] = false
        app.setAwaitsDefaults("Achaea", true)
        try game.loaded()
        #expect(engine.configValues["enableGMCP"] == .bool(false))
        #expect(engine.configValues["autoClearInputLine"] == .bool(true))
        #expect(engine.configValues["consoleBufferSize"] == .double(10_000))
        // The rest stay Mudlet's, which Mudlet may have picked for the game
        #expect(engine.configValues["enableMSDP"] == .bool(false))
        #expect(!app.awaitsDefaults("Achaea"))
        #expect(game.value(AppSetting.gmcp) == false)

        engine.configValues["enableGMCP"] = .bool(true)
        try game.loaded()
        #expect(engine.configValues["enableGMCP"] == .bool(true))
    }

    @Test func aGameTheAppDidNotAddKeepsItsOwn() throws {
        app[AppSetting.gmcp] = false
        try game.loaded()
        #expect(engine.configValues["enableGMCP"] == .bool(true))
        #expect(game.value(AppSetting.gmcp) == true)
        #expect(game.value(AppSetting.clearInputAfterSend) == false)
    }

    @Test func untilMudletGivesOneTheAppsValueIsShown() throws {
        app[AppSetting.mapRoomSize] = 8
        #expect(game.value(AppSetting.mapRoomSize) == 8)
        engine.configValues["mapRoomSize"] = nil
        try game.refresh()
        #expect(game.value(AppSetting.mapRoomSize) == 8)
    }

    @Test func aChangeIsWhatMudletThenHolds() throws {
        try game.loaded()
        try game.change(AppSetting.mapExitSize, to: 2)
        #expect(engine.configValues["mapExitSize"] == .double(25))
        #expect(game.value(AppSetting.mapExitSize) == 2)
        try game.change(AppSetting.foregroundColour, to: 0x00FF00)
        #expect(engine.configValues["foregroundColor"] == .string("#00ff00"))
        // A script changed one since
        engine.configValues["echoLuaErrors"] = .bool(true)
        try game.refresh()
        #expect(game.value(AppSetting.showScriptErrors) == true)
    }

    @Test func aChangeMudletRefusesSaysWhy() throws {
        try game.loaded()
        engine.configValues["enableMSP"] = .string("not a switch")
        #expect(throws: EngineRefusal("enableMSP: wrong type")) {
            try game.change(AppSetting.msp, to: false)
        }
        #expect(game.value(AppSetting.msp) == true)
        engine.configValues["enableMXP"] = .string("not a switch")
        #expect(throws: EngineRefusal("enableMSP: wrong type; enableMXP: wrong type")) {
            try game.reset([AppSetting.mxp, AppSetting.msp, AppSetting.gmcp])
        }
    }

    @Test func aRefusedChangeDoesNotWaitForTheNextConnection() throws {
        try game.loaded()
        game.isConnected = true
        // A script changed it since it was read, and Mudlet refuses what is given now
        engine.configValues["enableGMCP"] = .string("odd")
        #expect(throws: EngineRefusal.self) { try game.change(AppSetting.gmcp, to: false) }
        #expect(!game.settingAwaitsConnection)
    }

    @Test func whatANewGameDidNotTakeIsSaid() throws {
        app.setAwaitsDefaults("Achaea", true)
        engine.configValues["consoleBufferSize"] = nil
        #expect(try game.loaded() == ["consoleBufferSize": "unknown key"])
        #expect(!app.awaitsDefaults("Achaea"))
    }

    @Test func theScreenKeepsTheGamesScrollbackLengthAsFarAsTheDeviceKeepsLines() throws {
        let device = ScrollbackBudget.maxLines(
            totalMemBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory), lowRamDevice: false)
        #expect(game.screenLines == 10_000, "the app's, until Mudlet gives the game's")
        engine.configValues["consoleBufferSize"] = .double(3000)
        try game.refresh()
        #expect(game.screenLines == 3000)
        engine.configValues["consoleBufferSize"] = .double(Double(device) + 1000)
        try game.refresh()
        #expect(game.screenLines == device)
        engine.configValues["consoleBufferSize"] = .double(3000)
        engine.configValues["useMaxConsoleBufferSize"] = .bool(true)
        try game.refresh()
        #expect(game.screenLines == device)
    }

    @Test func resetPutsBackWhatMudletStartsAProfileWith() throws {
        try game.loaded()
        try game.change(AppSetting.foregroundColour, to: 0x123456)
        try game.change(AppSetting.clearInputAfterSend, to: true)
        try game.reset([AppSetting.foregroundColour, AppSetting.clearInputAfterSend])
        #expect(game.value(AppSetting.foregroundColour) == 0xC0C0C0)
        #expect(game.value(AppSetting.clearInputAfterSend) == false)
    }

    @Test func aSettingReadAsTheGameConnectsWaitsForTheNextConnection() throws {
        try game.loaded()
        try game.change(AppSetting.gmcp, to: false)
        #expect(!game.settingAwaitsConnection)
        game.isConnected = true
        try game.change(AppSetting.mapRoomSize, to: 3)
        #expect(!game.settingAwaitsConnection)
        // Given what it already holds, nothing waits, read or not
        let unread = ProfileSettings(name: "Achaea", engine: engine, app: app)
        unread.isConnected = true
        try unread.change(AppSetting.mssp, to: true)
        #expect(!unread.settingAwaitsConnection)
        try game.change(AppSetting.gmcp, to: false)
        try game.reset([AppSetting.mssp])
        #expect(!game.settingAwaitsConnection)
        try game.change(AppSetting.gmcp, to: true)
        #expect(game.settingAwaitsConnection)
        game.settingAwaitsConnectionShown()
        #expect(!game.settingAwaitsConnection)
    }

    @Test func whatWaitsForTheNextConnectionIsDroppedAsTheConnectionEnds() throws {
        try game.loaded()
        game.isConnected = true
        try game.change(AppSetting.gmcp, to: false)
        #expect(game.settingAwaitsConnection)
        game.isConnected = false
        #expect(!game.settingAwaitsConnection)
    }

    @Test func aSettingForEveryGameIsTheAppsAndEachOpenGamesSayingWhichRefused() throws {
        let other = FakeEngine()
        let second = ProfileSettings(name: "Other", engine: other, app: app)
        try game.loaded()
        let refused = app.setForEveryGame(AppSetting.blinkText, true, open: [game, second])
        #expect(app[AppSetting.blinkText] == true)
        #expect(engine.configValues["enableBlinkText"] == .bool(true))
        #expect(refused == ["Other": EngineRefusal("enableBlinkText: unknown key")])
    }
}
