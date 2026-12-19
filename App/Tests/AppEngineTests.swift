import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

@MainActor
struct AppEngineTests {
    private func makeEngine() throws -> AppEngine {
        try makeEngineAndControl().engine
    }

    private func makeEngineAndControl() throws -> (engine: AppEngine, control: FakeEngineControl) {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(
            passwords: passwords, control: control, settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        return (engine, control)
    }

    @Test func aGameAddedInTheAppAwaitsTheAppsSettings_untilItIsDeleted() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: nil)
        #expect(engine.settings.awaitsDefaults("Fake"))
        engine.settings.setAwaitsDefaults("Fake", false)
        try engine.save(Profile(name: "Fake", host: "other.example", port: 4000), password: nil)
        #expect(!engine.settings.awaitsDefaults("Fake"), "an edit is no new game")
        try engine.save(Profile(name: "fake", host: "other.example", port: 4000), password: nil)
        #expect(!engine.settings.awaitsDefaults("fake"), "nor is one spelt in another case")
        engine.settings.setAwaitsDefaults("Fake", true)
        try engine.delete("Fake")
        #expect(!engine.settings.awaitsDefaults("Fake"))
    }

    // Until Mudlet gives a setting, a game falls back on the engine's app settings, the ones the settings screen changes
    @Test func aGameFallsBackOnTheEnginesAppSettings() throws {
        let engine = try makeEngine()
        engine.settings.set(AppSetting.blinkText, true)
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: nil)
        let game = try #require(try engine.connect("Fake"))
        #expect(game.blinkText)
        engine.settings.set(AppSetting.blinkText, false)
        #expect(!game.blinkText)
    }

    @Test func aSavedProfileConnectsAndShowsTheGame() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: "secret")
        #expect(engine.profiles.map(\.name) == ["Fake"])
        #expect(engine.hasPassword("Fake"))

        let game = try #require(try engine.connect("Fake"))
        #expect(game.connection == .connected)
        #expect(game.lines.map(\.text) == ["Welcome to Fake MUD!", "", "What is your name? "])
        #expect(game.lines.last?.isPrompt == true)
        game.engine.send("Ann")
        #expect(game.hidesInput)
    }

    @Test func aKeychainThatFailsIsSaidOnDeleteAndConnect() throws {
        let secrets = MemorySecrets()
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(passwords: PasswordStore(items: secrets), control: control)
        control.host = engine
        try engine.save(Profile(name: "Fake", host: "fake.example", login: "Ann"), password: "secret")
        try engine.save(Profile(name: "Open", host: "fake.example"), password: nil)
        secrets.failing = SecretItemsError(status: -25308)
        #expect(throws: PasswordNotKept.self) { try engine.connect("Fake") }
        #expect(engine.game("Fake") == nil)
        // A game with no character to log in connects with no password to read
        #expect(try engine.connect("Open") != nil)
        // The profile stays till its passwords go, so none is left for the next of its name
        #expect(throws: PasswordNotKept.self) { try engine.delete("Fake") }
        #expect(engine.profiles.map(\.name).contains("Fake"))
        #expect(String(describing: PasswordNotKept()) == String(localized: .passwordNotKept))
    }

    @Test func deletingAProfileForgetsItsPasswords() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        engine.passwords.set("Fake", "proxy secret", .proxy)
        try engine.delete("Fake")
        #expect(engine.profiles.isEmpty)
        #expect(try engine.passwords.password("Fake") == nil)
        #expect(try engine.passwords.password("Fake", .proxy) == nil)
    }

    @Test func deletingAProfileForgetsItsDiagonalDirections() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        PadSettings.setDiagonals(false, game: "Fake")
        try engine.delete("Fake")
        #expect(PadSettings.diagonals("Fake"), "a profile added again by that name starts with them, as a new one does")
    }

    @Test func forgettingAPasswordOnSaveRemovesIt() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil, forgetPassword: true)
        #expect(!engine.hasPassword("Fake"))
    }

    @Test func theEngineRefusesABadName() throws {
        let engine = try makeEngine()
        #expect(throws: EngineRefusal.self) {
            try engine.save(Profile(name: "a/b", host: "fake.example"), password: nil)
        }
    }

    @Test func aClosedGameIsGone() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        try engine.close("Fake")
        #expect(engine.game("Fake") == nil)
    }

    @Test func theOpenGamesAreCountedForTheSwitcher_andItsFrontIsTheEngines() throws {
        let engine = try makeEngine()
        let control = try #require(engine.control as? FakeEngineControl)
        for (name, port) in [("Alpha", 4001), ("Beta", 4002)] {
            try engine.save(Profile(name: name, host: "fake.example", port: port), password: nil)
            try engine.connect(name)
        }
        #expect(engine.openGames.games.map(\.name) == ["Alpha", "Beta"])
        #expect(engine.openGames.front == "Beta")

        let alpha = try #require(engine.game("Alpha"))
        alpha.engine.send("Ann")
        alpha.attention(0)
        let unseen = try #require(engine.openGames.game("Alpha"))
        #expect(unseen.unread > 0)
        #expect(unseen.attention)
        #expect(engine.openGames.game("Beta")?.unread == 0)

        #expect(engine.setFront("Alpha"))
        #expect(control.front == "Alpha")
        #expect(engine.openGames.game("Alpha")?.unread == 0)
        #expect(engine.openGames.game("Alpha")?.attention == false)
        alpha.engine.send("secret")
        #expect(engine.openGames.game("Alpha")?.unread == 0)
        #expect(!engine.setFront("Gamma"))
        #expect(control.front == "Alpha")
    }

    @Test func aScriptsGagOrClearReachesTheSwitchersNewestText() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Alpha", host: "fake.example", port: 4001), password: nil)
        try engine.connect("Alpha")
        let alpha = try #require(engine.game("Alpha"))
        alpha.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 7)
        alpha.line("A cat leaves.", runs: [], isPrompt: false, time: 0, lineId: 8)
        #expect(engine.openGames.game("Alpha")?.latestText == "A cat leaves.")
        alpha.lineUpdated(8, text: "", runs: [], isPrompt: false, deleted: true)
        #expect(engine.openGames.game("Alpha")?.latestText == "A rat arrives.", "a gagged line is not the newest")
        alpha.cleared()
        #expect(engine.openGames.game("Alpha")?.latestText == "")
    }

    @Test func closingTheFrontGameBringsTheOneToItsRight_inTheEngineToo() throws {
        let engine = try makeEngine()
        let control = try #require(engine.control as? FakeEngineControl)
        for (name, port) in [("Alpha", 4001), ("Beta", 4002), ("Gamma", 4003)] {
            try engine.save(Profile(name: name, host: "fake.example", port: port), password: nil)
            try engine.connect(name)
        }
        engine.setFront("Alpha")
        try engine.close("Alpha")
        #expect(engine.openGames.games.map(\.name) == ["Beta", "Gamma"])
        #expect(engine.openGames.front == "Beta")
        #expect(control.front == "Beta")
    }

    @Test func aGameOpenedIsTheEnginesFront_thoughTheEngineTellsOfItLater() throws {
        let engine = try makeEngine()
        let control = try #require(engine.control as? FakeEngineControl)
        try engine.save(Profile(name: "Alpha", host: "fake.example", port: 4001), password: nil)
        // As the live engine does, from its queue: the open returns before the host hears of the game
        control.host = nil
        #expect(try engine.connect("Alpha") == nil)
        #expect(control.front == "Alpha")
    }

    @Test func openOfflineOpensWithTheStoredPasswordsAndDoesNotConnect() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        engine.passwords.set("Fake", "proxy secret", .proxy)

        let game = try #require(try engine.openOffline("Fake"))
        #expect(game.connection == .disconnected)
        #expect(control.front == "Fake")
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret", proxy: "proxy secret"))
        #expect(control.session("Fake")?.calls.contains { $0.hasPrefix("connectTo") } == false)
    }

    @Test func openOfflineBringsAnOpenGameToTheFrontAsItIs() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "One", host: "one.example"), password: nil)
        try engine.save(Profile(name: "Two", host: "two.example"), password: nil)
        let one = try #require(try engine.connect("One"))
        try engine.connect("Two")
        #expect(control.front == "Two")

        #expect(try engine.openOffline("One") === one)
        #expect(control.front == "One")
        #expect(engine.openGames.front == "One")
        #expect(control.open.count == 2)
        #expect(one.connection == .connected)
    }

    @Test func theProxyIsKnownAndSetOnlyWhileTheGameIsLoaded() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let proxy = Proxy(use: true, host: "proxy.example", port: 1080, user: "ann")
        #expect(try engine.proxy(for: "Fake") == nil)
        #expect(throws: GameNotLoaded.self) {
            try engine.setProxy(proxy, for: "Fake", password: nil)
        }

        try engine.openOffline("Fake")
        engine.profileState("Fake", state: .starting)
        #expect(try engine.proxy(for: "Fake") == nil)
        engine.profileState("Fake", state: .loaded)
        #expect(engine.isLoaded("fake"))
        #expect(try engine.proxy(for: "Fake") == Proxy())
        try engine.setProxy(proxy, for: "Fake", password: "proxy secret")
        #expect(try engine.proxy(for: "Fake") == proxy)
        #expect(try engine.passwords.password("Fake", .proxy) == "proxy secret")

        try engine.close("Fake")
        #expect(!engine.isLoaded("Fake"))
        #expect(try engine.proxy(for: "Fake") == nil)
    }

    @Test func theProxyPasswordIsKeptReplacedOrForgottenWhileTheGameIsClosed() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.setProxy(nil, for: "Fake", password: "first")
        try engine.setProxy(nil, for: "Fake", password: nil)
        #expect(try engine.passwords.password("Fake", .proxy) == "first")
        try engine.setProxy(nil, for: "Fake", password: "second")
        #expect(try engine.passwords.password("Fake", .proxy) == "second")
        try engine.setProxy(nil, for: "Fake", password: "")
        #expect(!engine.hasPassword("Fake", .proxy))
    }
}
