import Foundation
import MudletCore
import MudletCoreTesting
import Testing
import UIKit

@testable import Mudlet

@MainActor
struct AppEngineTests {
    /// Waits for what a test then checks, rather than so long: CI's simulator can stand still for seconds
    private func until(_ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func makeEngine(webPages: ScriptWebPageOpener = ScriptWebPageOpener()) throws -> AppEngine {
        try makeEngineAndControl(webPages: webPages).engine
    }

    private func makeEngineAndControl(
        webPages: ScriptWebPageOpener = ScriptWebPageOpener()
    ) throws -> (engine: AppEngine, control: FakeEngineControl) {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(
            passwords: passwords, control: control, settings: AppSettings(store: MemorySettingsStore()),
            webPages: webPages)
        control.host = engine
        return (engine, control)
    }

    final class PostedNotifications: GameNotificationPosting {
        var shown: [GameNotices.Show] = []
        var cancelled: [[String]] = []
        var tells: [String] = []
        func postTell(game: String, title: String, text: String, expireMs: Int) {
            tells.append("\(game): \(title) \(text) \(expireMs)")
        }
        func show(_ show: GameNotices.Show) { shown.append(show) }
        func cancelNewText(_ games: [String]) { cancelled.append(games) }
    }

    // A game's text reaches its "new game text" notification while the app is away, with the line where the player
    // allows it, and the notification goes as the game closes
    @Test func aGameThatAsksWhileTheAppIsAwayIsNoticed_untilItCloses() throws {
        let posted = PostedNotifications()
        let control = FakeEngineControl(host: nil)
        let settings = AppSettings(store: MemorySettingsStore())
        settings.set(AppSetting.gameTextInNotifications, true)
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control, settings: settings,
            notifications: posted)
        control.host = engine
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: nil)
        let game = try #require(try engine.connect("Fake"))
        game.attention(0)
        #expect(posted.shown.isEmpty, "the app is in front")
        engine.alerts.appState(active: false)
        game.attention(0)
        game.line("Bob tells you: hi", runs: [], isPrompt: false, time: 0, lineId: 0)
        #expect(posted.shown.last == GameNotices.Show(game: "Fake", unread: 1, latest: "Bob tells you: hi"))
        try engine.close("Fake")
        #expect(posted.cancelled == [["Fake"]])
    }

    // A script's showNotification() is a tell under its game's name, the engine's own under none
    @Test func tellsAreFiledUnderTheirGame() throws {
        let posted = PostedNotifications()
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), notifications: posted)
        control.host = engine
        try engine.save(Profile(name: "Fake", host: "fake.example", port: 4000), password: nil)
        let game = try #require(try engine.connect("Fake"))
        game.notify(title: "Bob", text: "hi", expireMs: 5000)
        engine.controlFrontend().notify(title: "Mudlet", text: "updated", expireMs: 0)
        #expect(posted.tells == ["Fake: Bob hi 5000", ": Mudlet updated 0"])
    }

    @Test func aScriptsFilePickWaitsForThePlayer_andANewerOneReplacesIt() throws {
        let made = try makeEngineAndControl()
        let older = made.control.askForFile(title: "Pick a file")
        #expect(made.control.pickAnswers.isEmpty)
        #expect(made.engine.fileRequests.pending?.id == older)

        let newer = made.control.askForFile(title: "Another")
        #expect(made.engine.fileRequests.pending?.id == newer)
        #expect(made.engine.fileRequests.pending?.title == "Another")
        made.engine.fileRequests.cancel()
        #expect(made.control.pickAnswers == [older: "", newer: ""])
        #expect(made.control.pendingPick == nil)
        #expect(made.engine.fileRequests.pending == nil)
    }

    @Test func aScriptsPageOpensWhileAGameScreenShowsIt() throws {
        final class Opened { var urls: [URL] = [] }
        let opened = Opened()
        let webPages = ScriptWebPageOpener { url, done in
            opened.urls.append(url)
            done(true)
        }
        let engine = try makeEngine(webPages: webPages)
        let page = try #require(URL(string: "https://example.org/a"))
        #expect(!engine.openWebPage(page), "no game screen shows")
        let screen = UUID()
        webPages.screenAppeared(screen, active: true)
        #expect(engine.openWebPage(page))
        #expect(opened.urls == [page])
    }

    // Each string read was written by this app, so iOS shows no paste prompt: what the clipboard held before, perhaps
    // the Mac's through the Simulator, is not read
    @Test func aScriptsClipboardIsTheDevices() throws {
        let engine = try makeEngine()
        defer { UIPasteboard.general.items = [] }
        engine.setClipboardText("from a script")
        #expect(UIPasteboard.general.string == "from a script")
        UIPasteboard.general.string = "from the player"
        #expect(engine.clipboardText() == "from the player")
        UIPasteboard.general.items = []
        #expect(engine.clipboardText() == "", "an empty clipboard")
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
        let engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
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
        // The refused connect asks for nothing to be shown: the profile opened later by no connect is not
        secrets.failing = nil
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        #expect(engine.game("Fake") != nil)
        #expect(engine.shown?.name == "Open")
    }

    #if DEBUG
        @Test func theSelfTestsProfileFeedsTheSelfTestAndIsNoGame() throws {
            let engine = try makeEngine()
            engine.selfTestShown = true
            #expect(try engine.selfTest.connect(engine.control, host: "fake.example", port: "23", tls: false))
            #expect(engine.game(SelfTest.profile) == nil)
            #expect(engine.selfTest.lines == ["Welcome to Fake MUD!", "", "What is your name? "])
            let session = try #require(engine.selfTestSession)
            engine.selfTest.submit("Ann", to: session)
            #expect(engine.selfTest.lines.count > 3)
            // Spelt otherwise, it is the player's own
            #expect(!engine.isSelfTest("self-test"))
            try engine.close(SelfTest.profile)
            #expect(engine.selfTestSession == nil)
        }
        @Test func aSelfTestOpenedWithItsScreenGoneIsClosed() async throws {
            let engine = try makeEngine()
            #expect(try engine.selfTest.connect(engine.control, host: "fake.example", port: "23", tls: false))
            #expect(engine.selfTestSession != nil)
            try await until { engine.selfTestSession == nil }
            #expect(engine.selfTestSession == nil)
        }
    #endif

    @Test func deletingAProfileForgetsItsPasswords() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        engine.passwords.set("Fake", "proxy secret", .proxy)
        try engine.delete("Fake")
        #expect(engine.profiles.isEmpty)
        #expect(try engine.passwords.password("Fake") == nil)
        #expect(try engine.passwords.password("Fake", .proxy) == nil)
    }

    @Test func theEngineKeepsTheNameLastDeleted_notOneItRefused() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        #expect(engine.deleted == nil)
        try engine.delete("Fake")
        #expect(engine.deleted == "Fake")
        #expect(throws: (any Error).self) { try engine.delete("Missing") }
        #expect(engine.deleted == "Fake", "a refused delete leaves it")
        engine.forgetDeleted()
        #expect(engine.deleted == nil)
    }

    // As the desktop's Remove, which asks only where something would be lost
    @Test func aListedGamesProfileWithNothingToLoseIsDeletedUnasked() throws {
        let (engine, control) = try makeEngineAndControl()
        let listed = try #require(ListedGames.load().first)
        let profile = Profile(name: listed.name, host: listed.host)
        try engine.save(profile, password: nil)
        try engine.save(Profile(name: "Mine", host: "fake.example"), password: nil)
        #expect(!engine.deleteIfUnused("Mine", listed: [listed]), "the list would not offer it again")
        try engine.save(Profile(name: "Alt", host: listed.host, port: listed.port), password: nil)
        #expect(!engine.deleteIfUnused(listed.name, listed: [listed]), "nor this one, with another at its address")
        try engine.delete("Alt")
        #expect(engine.deleteIfUnused(listed.name, listed: [listed]))
        #expect(engine.deleted == listed.name)
        #expect(engine.profiles.map(\.name) == ["Mine"])

        try engine.save(profile, password: "secret")
        #expect(!engine.deleteIfUnused(listed.name, listed: [listed]), "its password would go")
        #expect(engine.hasPassword(listed.name))
        try engine.save(profile, password: nil, forgetPassword: true)
        control.usedProfiles = [listed.name]
        #expect(!engine.deleteIfUnused(listed.name, listed: [listed]), "it holds more than its connection details")
        #expect(engine.profiles.count == 2)
    }

    @Test func whatIsTypedIsSavedWithoutTheSpacesAroundIt() {
        let typed = Profile(name: " New ", host: " a.example ", login: "Gandalf ")
        let new = typed.trimmed(named: true)
        #expect(new.name == "New")
        #expect(new.host == "a.example")
        #expect(new.login == "Gandalf")
        #expect(typed.trimmed(named: false).name == " New ", "a saved one's name is its folder's")
    }

    @Test func deletingAProfileForgetsItsDiagonalDirections() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        PadSettings.setDiagonals(false, game: "Fake")
        try engine.delete("Fake")
        #expect(PadSettings.diagonals("Fake"), "a profile added again by that name starts with them, as a new one does")
    }

    @Test func deletingAProfileForgetsTheSizesItsConsolesWerePinchedTo() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        ConsoleZooms(profile: "Fake", store: UserDefaults.standard) { _ in true }.choose("chat", size: 14, reported: 10)
        try engine.delete("Fake")
        #expect(
            ConsoleZooms(profile: "Fake", store: UserDefaults.standard) { _ in true }.chosen("chat") == nil,
            "a profile added again by that name starts with its scripts' sizes")
    }

    @Test func deletingAProfileForgetsItsOfferedMapWasDecided() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let store = MapAutoDownloadStore()
        store.setDecided(profile: "Fake")
        try engine.delete("Fake")
        #expect(!store.decided(profile: "Fake"), "a profile added again by that name is offered its game's map again")
    }

    @Test func deletingAProfileForgetsThePackagesItShowedAnyway() throws {
        let engine = try makeEngine()
        let name = "Deleted \(UUID().uuidString)"
        try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        PackageInterfacePreferences().setShownAnyway(["GUI"], profile: name)
        try engine.delete(name)
        #expect(
            PackageInterfacePreferences().shownAnyway(profile: name).isEmpty,
            "a profile added again by that name shows none")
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

    private func makeEngine(_ control: FakeEngineControl, defaults: UserDefaults = .standard) -> AppEngine {
        AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), defaults: defaults)
    }

    @Test func theGameIsShownOnceTheEngineHasOpenedIt() throws {
        // No host yet: the real engine tells profileOpened after openProfile has returned
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        #expect(try engine.connect("Fake") == nil)
        #expect(engine.shown == nil)

        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: false)
        #expect(engine.shown?.name == "Fake")
    }

    @Test func connectingAnOpenGameShowsItAgainInFront() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.save(Profile(name: "Other", host: "other.example"), password: nil)
        try engine.connect("Fake")
        let first = try #require(engine.shown)
        try engine.connect("Other")
        try engine.connect("fake")
        #expect(engine.shown?.name == "Fake")
        #expect(engine.shown != first)
        #expect(engine.openGames.front == "Fake")
        #expect(control.front == "Fake")
        #expect(control.open.count == 2)
    }

    // A player's Disconnect, a drop, or Open offline leaves it open
    @Test func connectingAnOpenGameWhoseConnectionEndedConnectsItAgain() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let game = try #require(try engine.connect("Fake"))
        game.disconnect()
        #expect(game.connection == .disconnected)
        try engine.connect("fake")
        #expect(game.connection == .connected)
        #expect(control.open.count == 1)

        let fake = try #require(game.engine as? FakeEngine)
        let connects = fake.calls.count { $0.hasPrefix("connectTo") }
        try engine.connect("Fake")
        #expect(fake.calls.count { $0.hasPrefix("connectTo") } == connects, "connected already")
    }

    @Test func aGameOpenOfflineTappedWhileARestoreLoadsItConnects() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        // As the engine's restore: opened, and still loading when the host hears of it
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        #expect(session.connection == .disconnected)
        try engine.connect("Fake")
        #expect(session.connection == .connected)
    }

    @Test func aDisconnectedGameTappedAsItsCloseIsRefusedConnects() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let game = try #require(try engine.connect("Fake"))
        game.disconnect()
        engine.profileState("Fake", state: .closing)
        try engine.connect("Fake")
        #expect(game.connection == .disconnected)
        // The engine was refused the close, as while a script runs
        engine.profileState("Fake", state: .loaded)
        #expect(game.connection == .connected)
    }

    @Test func aDisconnectedGameTappedDuringAnothersLoadConnectsOnceThatIsOver() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Fake", "Loading"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        let game = try #require(try engine.connect("Fake"))
        game.disconnect()
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        try engine.connect("Fake")
        try engine.connect("fake")
        #expect(game.connection == .disconnected, "a call into the engine would wait for the load")
        #expect(engine.connectWaits("fake"))
        try await until { game.connection == .connected }
        #expect(game.connection == .connected)
        #expect(!engine.connectWaits("Fake"))
        #expect(engine.openGames.front == "Fake")
        let fake = try #require(game.engine as? FakeEngine)
        #expect(fake.calls.count { $0.hasPrefix("connectTo") } == 2, "its open's, and one for both taps")
    }

    @Test func aDisconnectedGameTappedWhileAnotherIsRestoredConnectsOnceThatIsOver() throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Fake", "Restored"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        let game = try #require(try engine.connect("Fake"))
        game.disconnect()
        try engine.openOffline("Restored")
        engine.profileState("Restored", state: .restoring)
        try engine.connect("Fake")
        #expect(game.connection == .disconnected)
        engine.profileState("Restored", state: .loaded)
        #expect(game.connection == .connected)
        #expect(control.open.count == 2)
    }

    // The engine answers the connect of one opened offline at once, and dials once the other has loaded
    @Test func anOfflineGameTappedDuringAnothersLoadWaitsUntilItConnects() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Fake", "Loading"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        let game = try #require(try engine.openOffline("Fake"))
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        try engine.connect("Fake")
        #expect(game.connection != .connected)
        #expect(engine.connectWaits("Fake"))
        try await until { game.connection == .connected }
        #expect(game.connection == .connected)
        try await until { !engine.connectWaits("Fake") }
        #expect(!engine.connectWaits("Fake"))
    }

    @Test func aConnectRefusedLateIsCountedForItsGameAlone() throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Fake", "Other"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
            try engine.openOffline(name)
        }
        control.openRefusal = EngineRefusal("refused")
        try engine.connect("Fake")
        #expect(engine.lateRefusal?.text == "refused")
        #expect(engine.connectRefusals("fake") == 1)
        #expect(engine.connectRefusals("Other") == 0)
        #expect(!engine.connectWaits("Fake"))
    }

    @Test func aConnectThatWaitsIsDroppedOnceThePlayerStopsTheGame() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Fake", "Loading"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        let game = try #require(try engine.connect("Fake"))
        game.disconnect()
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        try engine.connect("Fake")
        #expect(engine.connectWaits("Fake"))
        game.disconnect()
        #expect(!engine.connectWaits("Fake"), "nor is it said to")
        try await Task.sleep(for: .seconds(2))
        #expect(game.connection == .disconnected)
    }

    // The engine refuses a connect with `error: …` and changes nothing, so connecting again would end the connection
    @Test func connectingAnOpenGameStillOnlineAfterARefusalLeavesItsConnection() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let game = try #require(try engine.connect("Fake"))
        game.reconnect(to: engine.profiles.first)
        #expect(game.connection == .error("already connected"))
        let fake = try #require(game.engine as? FakeEngine)
        let connects = fake.calls.count { $0.hasPrefix("connectTo") }
        try engine.connect("Fake")
        #expect(fake.calls.count { $0.hasPrefix("connectTo") } == connects)
    }

    @Test func anOpenOfflineGameConnectsAsItsProfileIsTapped() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let game = try #require(try engine.openOffline("Fake"))
        #expect(game.connection != .connected)
        try engine.connect("Fake")
        #expect(game.connection == .connected)
        #expect(!engine.connectWaits("Fake"))
    }

    @Test func noMoreGamesOpenThanTheSwitcherSays() throws {
        let (engine, control) = try makeEngineAndControl()
        let names = (0...OpenGames.most).map { "Game \($0)" }
        for name in names { try engine.save(Profile(name: name, host: "fake.example"), password: nil) }
        for name in names.dropLast() { try engine.connect(name) }
        let last = try #require(names.last)
        let refused = try #require(throws: EngineRefusal.self) { try engine.connect(last) }
        #expect(refused.reason.contains("\(OpenGames.most)"))
        #expect(throws: EngineRefusal.self) { try engine.openOffline(last) }
        #expect(control.open.count == OpenGames.most)
        // One of those open is still shown, and a place that comes free is taken, as soon as its game begins to close
        try engine.connect(names[0])
        #expect(engine.openGames.front == names[0])
        engine.profileState(names[1], state: .closing)
        try engine.connect(last)
        #expect(engine.openGames.front == last)
    }

    @Test func aGameIsShownInTheWindowThatConnectedIt() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let window = UUID()
        try engine.connect("Fake", from: window)
        #expect(engine.shown?.window == window)
        try engine.connect("Fake", from: nil)
        #expect(engine.shown?.window == nil)
    }

    // A profile's first load takes seconds (Mudlet's default packages), over a minute on CI's simulator, and the app
    // goes on meanwhile: the connect returns at once, the game listed as starting, and is shown once loaded
    @Test func aConnectDoesNotWaitForTheGamesLoad() async throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        control.loadTime = .seconds(2)
        let window = UUID()
        try engine.connect("Fake", from: window)
        // However long that took: nothing ends the load but on this actor, which has not been let go
        #expect(engine.shown == nil, "the connect waited for the load")
        let starting = try #require(engine.openGames.game("Fake"))
        #expect(starting.state == .starting)
        #expect(engine.connectionState(of: starting) == .connecting(target: nil))
        #expect(!engine.setFront("Fake"), "its screen would wait for the load")
        try await until { engine.shown != nil }
        #expect(engine.shown?.name == "Fake")
        #expect(engine.shown?.window == window)
        #expect(engine.openGames.game("Fake")?.state == .loaded)
        #expect(control.front == "Fake")
    }

    // The app goes on during a load, so the player may turn to another game: the load ending takes it nothing over
    @Test func aGameThePlayerTurnsToDuringAnothersLoadKeepsTheScreen() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Loading", "Other", "Front"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        try engine.connect("Other")
        try engine.connect("Front")
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        #expect(engine.openGames.front == "Front", "the front's screen is still the one shown")
        #expect(control.front == "Front", "the engine's open made the loading game its front")
        #expect(engine.setFront("Other"))
        try await until { !engine.awaitsLoad("Loading") }
        #expect(engine.openGames.game("Loading")?.state == .loaded)
        #expect(engine.shown?.name == "Front")
        #expect(engine.openGames.front == "Other")
        #expect(control.front == "Other")
        // Nor once the player opened another offline, with room for it
        try engine.close("Front")
        try engine.save(Profile(name: "Offline", host: "fake.example"), password: nil)
        try engine.save(Profile(name: "Later", host: "fake.example"), password: nil)
        try engine.connect("Later")
        try engine.openOffline("Offline")
        try await until { !engine.awaitsLoad("Later") }
        #expect(engine.openGames.game("Later")?.state == .loaded)
        #expect(engine.openGames.front == "Offline")
    }

    // A connect's game whose start fails closes before it is shown: the engine's word for it is said in the window
    // that asked, as the game's screen would have shown it
    @Test func aConnectWhoseStartFailsSaysWhy() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        control.loadTime = .seconds(5)
        let window = UUID()
        try engine.connect("Fake", from: window)
        control.failStart("Fake", error: "the profile could not be read")
        #expect(engine.lateRefusal?.text == "start failed (1): the profile could not be read")
        #expect(engine.lateRefusal?.window == window)
        #expect(!engine.awaitsLoad("Fake"))
        #expect(engine.shown == nil)
    }

    // Neither a connect the engine refuses nor a turn to a game no longer open is a choice of a game: one loading is
    // still shown once loaded
    @Test func aLoadingGameIsShownAfterChoicesThatCameToNothing() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Loading", "Refused"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        control.openRefusal = EngineRefusal("refused")
        try engine.connect("Refused")
        control.openRefusal = nil
        #expect(engine.lateRefusal?.text == "refused")
        #expect(!engine.setFront("Gone"))
        try await until { engine.shown?.name == "Loading" }
        #expect(engine.shown?.name == "Loading")
    }

    // A switch by a swipe or Control+Tab goes past a game a connect still loads, whose screen would wait for the load,
    // and brings it once loaded
    @Test func aSwitchGoesPastAGameStillLoading() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["First", "Loading", "Third"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        func sides(_ name: String) -> GameSides {
            GameSides.around(name, in: engine.openGames.names, skipping: engine.loadingGames)
        }
        try engine.connect("First")
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        control.loadTime = .zero
        try engine.connect("Third")
        #expect(engine.openGames.names == ["First", "Loading", "Third"])
        #expect(sides("First").next == "Third")
        #expect(sides("Third").previous == "First")
        // From the loading game, as when the one shown closed and left it in front
        #expect(sides("Loading") == GameSides(previous: "First", next: "Third"))
        try await until { sides("First").next == "Loading" }
        #expect(sides("First").next == "Loading")
    }

    // The player's last choice is shown: a loading game chosen again after another is shown once loaded
    @Test func aLoadingGameChosenAgainIsShownOnceLoaded() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["Loading", "Front"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        try engine.connect("Front")
        control.loadTime = .milliseconds(500)
        try engine.connect("Loading")
        #expect(engine.setFront("Front"))
        #expect(!engine.setFront("Loading"))
        try await until { engine.shown?.name == "Loading" }
        #expect(engine.shown?.name == "Loading")
        #expect(engine.openGames.front == "Loading")
    }

    // The engine answers the open of a profile whose load waits for another's before that load: it is shown once
    // loaded, not on the answer
    @Test func aGameWhoseLoadWaitsForAnothersIsShownOnceLoaded() async throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        control.loadTime = .milliseconds(500)
        control.answersBeforeLoad = true
        try engine.connect("Fake")
        #expect(engine.shown == nil)
        #expect(engine.awaitsLoad("Fake"))
        try await until { engine.shown?.name == "Fake" }
        #expect(engine.shown?.name == "Fake")
        #expect(!engine.awaitsLoad("Fake"))
    }

    // Two loads at once: the last asked for is shown, the other waits in the list, loaded: the engine loads one at a
    // time, and the first's screen would wait for the second's load
    @Test func ofTwoGamesLoadingAtOnceTheLastAskedForIsShown() async throws {
        let (engine, control) = try makeEngineAndControl()
        for name in ["First", "Second"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        control.loadTime = .milliseconds(300)
        try engine.connect("First")
        try await Task.sleep(for: .milliseconds(100))
        try engine.connect("Second")
        try await until { engine.shown?.name == "Second" && !engine.awaitsLoad("First") }
        #expect(engine.shown?.name == "Second")
        #expect(engine.openGames.front == "Second")
        #expect(control.front == "Second")
        #expect(engine.openGames.game("First")?.state == .loaded)
        #expect(!engine.awaitsLoad("First"))
    }

    // A game closed during its load and connected again waits for its second load: the first's answer is not its
    @Test func aGameConnectedAgainAfterACloseDuringItsLoadWaitsForItsOwn() async throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        control.loadTime = .milliseconds(300)
        try engine.connect("Fake")
        try engine.close("Fake")
        control.loadTime = .seconds(2)
        try engine.connect("Fake")
        try await Task.sleep(for: .milliseconds(800))
        // Unless the machine stood still so long that its own is over too
        if engine.openGames.game("Fake")?.state != .loaded {
            #expect(engine.shown == nil, "shown on the first load's answer")
            #expect(engine.awaitsLoad("Fake"))
        }
        try await until { engine.shown?.name == "Fake" }
        #expect(engine.shown?.name == "Fake")
    }

    // A game a connect loads is shown once loaded wherever it was last asked for: a second connect, or a link's, takes
    // the screen for its window then, and Open offline waits for the load as well, as its screen would
    @Test func aGameAskedForAgainDuringItsLoadIsShownOnceLoaded() async throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        control.loadTime = .milliseconds(500)
        try engine.connect("Fake", from: UUID())
        let later = UUID()
        try engine.connect("Fake", from: later)
        #expect(try engine.openOffline("Fake") == nil)
        #expect(engine.shown == nil)
        #expect(control.open.count == 1)
        try await until { engine.shown?.name == "Fake" }
        #expect(engine.shown?.name == "Fake")
        #expect(engine.shown?.window == later)
        #expect(try engine.openOffline("Fake") != nil)
    }

    // A connect the engine refuses leaves nothing to show: the profile opened later, not by it, is shown in no window.
    // The refusal is said in the window that asked, as the engine gives it after the connect returns
    @Test func aRefusedConnectShowsNothingOnceTheProfileOpensAnotherWay() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        let window = UUID()
        control.openRefusal = EngineRefusal("refused")
        #expect(try engine.connect("Fake", from: window) == nil)
        #expect(engine.lateRefusal?.text == "refused")
        #expect(engine.lateRefusal?.window == window)
        #expect(!engine.awaitsLoad("Fake"))
        control.openRefusal = nil

        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: false)
        #expect(engine.game("Fake") != nil)
        #expect(engine.shown?.isFor(window: window) != true)
    }

    @Test func whatAWindowAskedForIsItsAloneAndWhatNoneAskedForIsEverys() {
        let asking = UUID()
        let other = UUID()
        let shown = ShownGame(name: "Fake", window: asking, serial: 1)
        #expect(shown.isFor(window: asking))
        #expect(!shown.isFor(window: other))
        #expect(ShownGame(name: "Fake", window: nil, serial: 1).isFor(window: other))
        let refusal = LateRefusal(text: "refused", window: asking, serial: 1)
        #expect(refusal.isFor(window: asking))
        #expect(!refusal.isFor(window: other))
        #expect(LateRefusal(text: "refused", window: nil, serial: 1).isFor(window: other))
    }

    // Previews and the UI tests: the fake engine, its passwords in memory and each engine's own, not the Keychain's
    @Test func theFakeEngineIsMadeWithPasswordsInMemory() throws {
        let engine = AppEngine.make(fake: true, profiles: [Profile(name: "Fake", host: "fake.example")])
        let other = AppEngine.make(fake: true)
        #expect(engine.control is FakeEngineControl)
        #expect(engine.profiles.map(\.name) == ["Fake"])
        defer { _ = engine.passwords.forget("Fake") }
        #expect(engine.passwords.set("Fake", "secret"))
        #expect(try engine.passwords.password("Fake") == "secret")
        #expect(try other.passwords.password("Fake") == nil)
    }

    @Test func twoConnectsAtOnceEachShowTheirGame() throws {
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Alpha", host: "a.example"), Profile(name: "Beta", host: "b.example")])
        let engine = makeEngine(control)
        // The real engine tells profileOpened of each after both connects have returned
        let first = UUID()
        let second = UUID()
        try engine.connect("Alpha", from: first)
        try engine.connect("Beta", from: second)
        let alpha = try #require(control.session("Alpha"))
        let beta = try #require(control.session("Beta"))
        _ = engine.profileOpened("Alpha", session: alpha, state: .starting, passwordGiven: false)
        #expect(engine.shown?.name == "Alpha")
        #expect(engine.shown?.window == first)
        _ = engine.profileOpened("Beta", session: beta, state: .starting, passwordGiven: false)
        #expect(engine.shown?.name == "Beta")
        #expect(engine.shown?.window == second)
    }

    @Test func aRestoredProfileIsGivenItsStoredPasswords() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        // As the engine's restore: opened with no passwords, before the host hears of it
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
        #expect(control.session("Fake") === session)
    }

    @Test func aRestoreClosedBeforeItsPasswordsArriveIsNotOpenedAgainByThem() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let restored = try #require(control.session("Fake"))
        // The engine closes the restored run before the app hears it opened: the passwords the app gives then find no
        // run, and the engine opens a new one with them, told after the old one's close
        try control.closeProfile("Fake")
        _ = engine.profileOpened("Fake", session: restored, state: .restoring, passwordGiven: false)
        let unasked = try #require(control.session("Fake"))
        #expect(unasked !== restored)
        engine.profileState("Fake", state: .closing)
        engine.profileClosed("Fake")
        _ = engine.profileOpened("Fake", session: unasked, state: .starting, passwordGiven: true)
        #expect(control.session("Fake") == nil)
        #expect(engine.game("Fake") == nil)
        #expect(engine.openGames.games.isEmpty)
    }

    @Test func aRunThePasswordsOpenedThatTheEngineWillNotCloseStaysAGame() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let restored = try #require(control.session("Fake"))
        try control.closeProfile("Fake")
        _ = engine.profileOpened("Fake", session: restored, state: .restoring, passwordGiven: false)
        let unasked = try #require(control.session("Fake"))
        engine.profileClosed("Fake")
        // Gone from the engine before the app's close reaches it, which the engine refuses
        try control.closeProfile("Fake")
        _ = engine.profileOpened("Fake", session: unasked, state: .starting, passwordGiven: true)
        #expect(engine.game("Fake")?.engine as? FakeEngine === unasked)
    }

    @Test func aConnectAfterAClosedRestoreKeepsTheRunThePasswordsOpened() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let restored = try #require(control.session("Fake"))
        try control.closeProfile("Fake")
        _ = engine.profileOpened("Fake", session: restored, state: .restoring, passwordGiven: false)
        let unasked = try #require(control.session("Fake"))
        engine.profileState("Fake", state: .closing)
        engine.profileClosed("Fake")
        // The player connects the game before the new run is told of: the engine connects that run
        let window = UUID()
        try engine.connect("Fake", from: window)
        _ = engine.profileOpened("Fake", session: unasked, state: .starting, passwordGiven: true)
        #expect(control.session("Fake") === unasked)
        #expect(engine.game("Fake")?.engine as? FakeEngine === unasked)
        #expect(engine.shown?.window == window)
    }

    @Test func theProfileRestoredFirstIsShownInAnyWindow() throws {
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Alpha", host: "a.example"), Profile(name: "Beta", host: "b.example")])
        let engine = makeEngine(control)
        // As the engine's restore: the front profile first, then the others, the host told after each has opened
        try control.openProfile("Alpha", passwords: ProfilePasswords(), connect: false, alongside: true)
        try control.openProfile("Beta", passwords: ProfilePasswords(), connect: false, alongside: true)
        let alpha = try #require(control.session("Alpha"))
        let beta = try #require(control.session("Beta"))
        _ = engine.profileOpened("Alpha", session: alpha, state: .restoring, passwordGiven: false)
        let shown = try #require(engine.shown)
        #expect(shown.name == "Alpha")
        #expect(shown.window == nil)
        _ = engine.profileOpened("Beta", session: beta, state: .restoring, passwordGiven: false)
        #expect(engine.shown == shown)
    }

    @Test func theSelfTestsRestoredProfileIsNotShown() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: SelfTest.profile, host: "127.0.0.1")])
        let engine = makeEngine(control)
        try control.openProfile(SelfTest.profile, passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session(SelfTest.profile))
        _ = engine.profileOpened(SelfTest.profile, session: session, state: .restoring, passwordGiven: false)
        #expect(engine.shown == nil)
    }

    @Test func aProfileOpenedByNoConnectIsNotShown() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: false)
        #expect(engine.shown == nil)
    }

    /// A suite of the test's own, which it removes with `forget` as it ends: each would be left on the simulator
    private func freshDefaults() throws -> (defaults: UserDefaults, suite: String) {
        let suite = "AppEngineTests-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    private func forget(_ fresh: (defaults: UserDefaults, suite: String)) {
        fresh.defaults.removePersistentDomain(forName: fresh.suite)
    }

    // What the start screen offers first: not a game only added, nor one the engine refused to open
    @Test func theGameLastInFrontIsKeptAndForgottenWithItsProfile() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        let control = FakeEngineControl(host: nil)
        let engine = makeEngine(control, defaults: defaults)
        control.host = engine
        for name in ["Fake", "Other", "Third"] {
            try engine.save(Profile(name: name, host: "fake.example"), password: nil)
        }
        #expect(engine.lastPlayed == nil)
        try engine.connect("Fake")
        #expect(engine.lastPlayed == "Fake")
        try engine.openOffline("Other")
        #expect(engine.lastPlayed == "Other")
        control.openRefusal = EngineRefusal("no")
        // The refusal comes with the engine's answer
        try engine.connect("Third")
        #expect(engine.lastPlayed == "Other")

        #expect(makeEngine(FakeEngineControl(host: nil), defaults: defaults).lastPlayed == "Other", "after a restart")

        #expect(engine.setFront("Fake"))
        #expect(engine.lastPlayed == "Fake", "turned to while open")
        #expect(engine.setFront("Other"))
        try engine.close("Other")
        #expect(engine.lastPlayed == "Fake", "the one the close left in front")
        try engine.close("Fake")
        #expect(engine.lastPlayed == "Fake")
        try engine.delete("fake")
        #expect(engine.lastPlayed == nil)
        #expect(defaults.string(forKey: AppEngine.lastPlayedKey) == nil)
    }

    @Test func aFirstRunWithNoProfileForgetsTheKeychainsPasswordsOnceStarted() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        let engine = makeEngine(FakeEngineControl(host: nil), defaults: defaults)
        #expect(engine.passwords.set("Old game", "secret"))
        engine.start()
        #expect(!engine.hasPassword("Old game"))
        #expect(defaults.bool(forKey: AppEngine.installRunKey))
        // Once only: a password kept after the start stays through another
        #expect(engine.passwords.set("New game", "secret"))
        engine.start()
        #expect(engine.hasPassword("New game"))
    }

    @Test func aLaterRunWithNoProfileKeepsThePasswords() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        defaults.set(true, forKey: AppEngine.installRunKey)
        let engine = makeEngine(FakeEngineControl(host: nil), defaults: defaults)
        #expect(engine.passwords.set("Old game", "secret"))
        engine.start()
        #expect(engine.hasPassword("Old game"))
    }

    @Test func aFirstRunWithProfilesKeepsTheirPasswords() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control, defaults: defaults)
        #expect(engine.passwords.set("Fake", "secret"))
        engine.start()
        #expect(engine.hasPassword("Fake"))
        #expect(defaults.bool(forKey: AppEngine.installRunKey))
    }

    // An upgrade whose engine did not start lists no profile, as a new install does: its passwords are no earlier
    // install's leftovers, and the next launch looks again
    @Test(arguments: [true, false])
    func aFirstRunForgetsTheKeychainsPasswordsOnlyIfItsEngineRuns(runs: Bool) throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        let control = FakeEngineControl(host: nil)
        var starts = 0
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), defaults: defaults,
            startEngine: { host in
                starts += 1
                control.host = host
                return runs
            })
        #expect(!engine.started)
        #expect(engine.passwords.set("Old game", "secret"))
        engine.start()
        #expect(engine.started)
        #expect(control.host === engine)
        #expect(engine.hasPassword("Old game") == !runs)
        #expect(defaults.bool(forKey: AppEngine.installRunKey) == runs)
        // Each iPad window's first frame calls start(): the engine starts once
        engine.start()
        #expect(starts == 1)
    }

    // The list says the engine is starting rather than that there is no game, and the first run is looked for once
    // the engine runs, which it tells with profilesChanged
    @Test func anEngineThatWaitsToStartListsNothing_untilItRuns() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), defaults: fresh.defaults,
            startEngine: { host in
                control.host = host
                return false
            })
        #expect(!engine.running)
        #expect(engine.passwords.set("Old game", "secret"))
        engine.start()
        #expect(engine.started)
        #expect(!engine.running)
        #expect(engine.hasPassword("Old game"))

        engine.profilesChanged()
        #expect(engine.running)
        #expect(!engine.hasPassword("Old game"))
        #expect(fresh.defaults.bool(forKey: AppEngine.installRunKey))
    }

    @Test func aFirstRunWithTheKeychainLockedForgetsNothing_untilALaterLaunch() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let defaults = fresh.defaults
        let secrets = MemorySecrets()
        let passwords = PasswordStore(items: secrets)
        #expect(passwords.set("Old game", "secret"))
        func launch() -> AppEngine {
            let engine = AppEngine(
                passwords: passwords, control: FakeEngineControl(host: nil),
                settings: AppSettings(store: MemorySettingsStore()), defaults: defaults)
            engine.start()
            return engine
        }
        secrets.failing = SecretItemsError(status: -25308)
        _ = launch()
        #expect(!defaults.bool(forKey: AppEngine.installRunKey))
        secrets.failing = nil
        #expect(try passwords.password("Old game") == "secret")
        _ = launch()
        #expect(try passwords.password("Old game") == nil)
        #expect(defaults.bool(forKey: AppEngine.installRunKey))
    }

    // The games it would have brought back are not there to tell it; a connection is the game's own banner's
    @Test func aRestoreThatBringsNoGameBackIsSaid() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        for value in ["restoring Fake", "reconnecting fake.example:23", "notReconnected fake.example:23", "cancelled"] {
            engine.engineStatus("restore", value: value)
        }
        #expect(engine.lateRefusal == nil)
        engine.engineStatus("restore", value: "gaveUp 3 10")
        #expect(engine.lateRefusal?.text == String(localized: .restoreGaveUp("3", "10")))
        #expect(engine.lateRefusal?.window == nil)
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        engine.engineStatus("restore", value: "failed it could not be read")
        #expect(engine.lateRefusal?.text == String(localized: .restoreFailed("Fake", "it could not be read")))
        #expect(engine.lateRefusals.map(\.serial) == [1, 2], "each is there for a window told of both at once")
    }

    // A restore while the Keychain is locked runs without the password, which a connect would have refused: said all
    // the same, in any window
    @Test func aRestoreTheKeychainGivesNoPasswordIsSaid() throws {
        let secrets = MemorySecrets()
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Fake", host: "fake.example", login: "Ann")])
        let engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        #expect(engine.passwords.set("Fake", "secret"))
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        secrets.failing = SecretItemsError(status: -25308)
        _ = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        #expect(engine.lateRefusal?.text == String(localized: .passwordNotKept))
        #expect(engine.lateRefusal?.window == nil)
        #expect(engine.lateRefusal?.serial == 1, "said once")
        #expect(control.passwordsGiven == ProfilePasswords())
        #expect(engine.game("Fake") != nil, "the game runs on")

        // A connect reads them again: refused while there are none to be had, then given before the game connects
        engine.profileState("Fake", state: .loaded)
        try engine.connect("Fake")
        #expect(engine.lateRefusal?.serial == 2)
        #expect(session.connection == .disconnected)
        secrets.failing = nil
        try engine.connect("Fake")
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
        #expect(session.connection == .connected)
    }

    // The restore connected it, with no password for the game to take
    @Test func aConnectReadsThePasswordTheKeychainDidNotGiveARestore() throws {
        let secrets = MemorySecrets()
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Fake", host: "fake.example", login: "Ann")])
        let engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        #expect(engine.passwords.set("Fake", "secret"))
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        secrets.failing = SecretItemsError(status: -25308)
        session.frontend = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        engine.profileState("Fake", state: .loaded)
        session.connectTo(host: "fake.example", port: 23, tls: nil)
        session.disconnectFromGame()
        secrets.failing = nil
        try engine.connect("Fake")
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
        #expect(session.connection == .connected)
    }

    // Said as a Keychain's refusal is; and with no profilePasswordGiven to come of it, the restored run's close is its
    // own, so the profile's next run is a game, not one the passwords opened
    @Test func aRestoreTheEngineRefusesItsPasswordsIsSaid() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let session = try #require(control.session("Fake"))
        control.openRefusal = EngineRefusal("refused")
        _ = engine.profileOpened("Fake", session: session, state: .restoring, passwordGiven: false)
        #expect(engine.lateRefusal?.text == "refused")
        #expect(engine.lateRefusal?.window == nil)
        control.openRefusal = nil

        engine.profileClosed("Fake")
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: false)
        #expect(engine.game("Fake") != nil)
        #expect(control.session("Fake") === session)
    }

    @Test func aConnectWhileTheRunThePasswordsOpenedClosesIsOpenedOnceClosed() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try control.openProfile("Fake", passwords: ProfilePasswords(), connect: false, alongside: true)
        let restored = try #require(control.session("Fake"))
        try control.closeProfile("Fake")
        _ = engine.profileOpened("Fake", session: restored, state: .restoring, passwordGiven: false)
        let unasked = try #require(control.session("Fake"))
        engine.profileState("Fake", state: .closing)
        engine.profileClosed("Fake")
        // The app closes the run the passwords opened; the player connects before the engine tells of that close,
        // which the engine would refuse an open during
        _ = engine.profileOpened("Fake", session: unasked, state: .starting, passwordGiven: true)
        #expect(control.session("Fake") == nil)
        let window = UUID()
        #expect(try engine.connect("Fake", from: window) == nil)
        #expect(control.session("Fake") == nil)

        engine.profileClosed("Fake")
        let new = try #require(control.session("Fake"))
        #expect(new !== unasked)
        _ = engine.profileOpened("Fake", session: new, state: .starting, passwordGiven: true)
        #expect(engine.game("Fake")?.engine as? FakeEngine === new)
        #expect(engine.shown?.window == window)
    }

    @Test func aGameConnectedWhileItClosesIsOpenedOnceClosed() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        let old = try #require(control.session("Fake"))
        let before = try #require(engine.shown)
        // As the engine tells of a close it has begun, which it refuses to open again until it has ended
        engine.profileState("Fake", state: .closing)
        let window = UUID()
        #expect(!engine.showsAnother)
        #expect(try engine.connect("fake", from: window) == nil)
        #expect(engine.showsAnother)
        #expect(control.session("Fake") === old)
        #expect(engine.shown == before)

        try control.closeProfile("Fake")
        let new = try #require(control.session("Fake"))
        #expect(new !== old)
        #expect(engine.shown?.window == window)
        #expect(engine.shown != before)
        #expect(!engine.showsAnother)
    }

    @Test func aGameConnectedAsTheAppClosesItIsOpenedOnceClosed() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        let old = try #require(control.session("Fake"))
        // The real engine tells of the close after closeProfile returns
        control.host = nil
        try engine.close("Fake")
        control.host = engine
        try engine.connect("Fake")
        #expect(control.session("Fake") == nil)

        engine.profileClosed("Fake")
        let new = try #require(control.session("Fake"))
        #expect(new !== old)
        #expect(engine.game("Fake")?.engine as? FakeEngine === new)
    }

    // No profileClosed follows a close the engine refused, which a connect waiting for it would wait for forever
    @Test func aCloseRefusedLeavesTheGameToOpen() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        #expect(throws: EngineRefusal.self) { try engine.close("Fake") }
        let game = try engine.connect("Fake")
        #expect(game != nil)
        #expect(control.session("Fake") != nil)
    }

    @Test func aGameClosedAsItLoadsStaysClosingThroughItsLoadedState() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        control.host = nil
        try engine.close("Fake")
        // The engine closes a profile still loading once it has loaded, telling loaded first
        engine.profileState("Fake", state: .loaded)
        #expect(try engine.connect("Fake") == nil)
        #expect(control.session("Fake") == nil)
    }

    @Test func aConnectWaitingForARefusedCloseShowsTheGameStillOpen() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        let session = try #require(control.session("Fake"))
        let before = try #require(engine.shown)
        engine.profileState("Fake", state: .closing)
        let window = UUID()
        try engine.connect("Fake", from: window)
        #expect(engine.shown == before)
        // The engine was refused the close, as while a script runs: the profile runs on
        engine.profileState("Fake", state: .loaded)
        #expect(engine.shown != before)
        #expect(engine.shown?.window == window)
        #expect(control.session("Fake") === session)
    }

    @Test func aConnectWaitingForAClosePutsALateRefusalToItsWindow() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        engine.profileState("Fake", state: .closing)
        let window = UUID()
        try engine.connect("Fake", from: window)
        // The close ends, and the profile is deleted, before the app hears of either
        control.host = nil
        try control.closeProfile("Fake")
        try control.deleteProfile("Fake", onlyUnused: false)
        engine.profileClosed("Fake")
        #expect(engine.lateRefusal?.window == window)
        #expect(engine.lateRefusal?.text.isEmpty == false)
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

    // Connect on a game open already brings it to the switcher's front as well as the engine's, whatever case it is
    // asked for in
    @Test func connectingAnOpenGameBringsItToTheSwitchersFront() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "One", host: "one.example"), password: nil)
        try engine.save(Profile(name: "Two", host: "two.example"), password: nil)
        let one = try #require(try engine.connect("One"))
        try engine.connect("Two")
        #expect(engine.openGames.front == "Two")

        #expect(try engine.connect("one") === one)
        #expect(engine.openGames.front == "One")
        #expect(control.front == "One")
        #expect(control.open.count == 2)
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

    // As Android's editor: the engine keeps the passwords a game was given as it opened, so a reconnect would log in
    // with those
    @Test func aPasswordSavedForAnOpenGameIsGivenToItForItsNextLogin() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example", login: "hero"), password: nil)
        let game = try #require(try engine.connect("Fake"))
        #expect(control.passwordsGiven == ProfilePasswords())

        try engine.save(Profile(name: "Fake", host: "fake.example", login: "hero"), password: "secret")
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
        #expect(engine.game("Fake") === game)
        #expect(control.open.count == 1)

        try engine.save(Profile(name: "Fake", host: "fake.example", login: "hero"), password: nil, forgetPassword: true)
        #expect(control.passwordsGiven == ProfilePasswords())
    }

    @Test func aProxyPasswordSavedForAnOpenGameIsGivenToIt() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try engine.connect("Fake")

        try engine.setProxy(nil, for: "Fake", password: "proxy secret")
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret", proxy: "proxy secret"))
    }

    // The real engine tells profileOpened after openProfile has returned: a game still opening has read the
    // passwords as they were, and is given the new ones once the engine has told of its run
    @Test func aPasswordSavedForAGameStillOpeningIsGivenToItOnceOpened() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        #expect(try engine.connect("Fake") == nil)

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        #expect(control.passwordsGiven == ProfilePasswords())
        control.host = engine
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: false)
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
        #expect(control.open.count == 1)
    }

    @Test func aPasswordSavedForAGameOpeningOfflineIsGivenToItOnceOpened() throws {
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = makeEngine(control)
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "old")
        #expect(try engine.openOffline("Fake") == nil)

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "new")
        #expect(control.passwordsGiven == ProfilePasswords(game: "old"))
        control.host = engine
        let session = try #require(control.session("Fake"))
        _ = engine.profileOpened("Fake", session: session, state: .starting, passwordGiven: true)
        #expect(control.passwordsGiven == ProfilePasswords(game: "new"))
    }

    // A script running refuses the close, and the game runs on
    @Test func aPasswordSavedForAGameWhoseCloseIsRefusedIsGivenToItAsItRunsOn() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        engine.profileState("Fake", state: .closing)

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        #expect(control.passwordsGiven == ProfilePasswords())
        engine.profileState("Fake", state: .loaded)
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
    }

    // The engine refuses a run on its way out before the app has heard: no alert for a save that was kept
    @Test func newPasswordsRefusedAnOpenGameAreGivenOnceItRunsOn() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        control.openRefusal = EngineRefusal("closing")

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        #expect(engine.lateRefusal == nil)
        control.openRefusal = nil
        engine.profileState("Fake", state: .closing)
        engine.profileState("Fake", state: .loaded)
        #expect(control.passwordsGiven == ProfilePasswords(game: "secret"))
    }

    // The engine may have closed the run before the app hears of it: passwords given then would open a run of their
    // own, which the app would only close again
    @Test func aPasswordSavedForAGameClosingIsNotGivenToIt() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        try engine.connect("Fake")
        engine.profileState("Fake", state: .closing)

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        #expect(control.passwordsGiven == ProfilePasswords())
    }

    @Test func aPasswordSavedForAGameNotOpenOpensNothing() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)

        try engine.save(Profile(name: "Fake", host: "fake.example"), password: "secret")
        try engine.setProxy(nil, for: "Fake", password: "proxy secret")
        #expect(control.open.isEmpty)
        #expect(control.passwordsGiven == ProfilePasswords())
    }

    @Test func openOfflineBringsAnOpenGameToTheFrontAsItIs() throws {
        let (engine, control) = try makeEngineAndControl()
        try engine.save(Profile(name: "One", host: "one.example"), password: nil)
        try engine.save(Profile(name: "Two", host: "two.example"), password: nil)
        let one = try #require(try engine.connect("One"))
        try engine.connect("Two")
        #expect(control.front == "Two")

        #expect(try engine.openOffline("one") === one)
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

    @Test func theGamesOnlineFollowTheirConnections() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        #expect(engine.gamesOnline.isEmpty)
        let game = try #require(try engine.connect("Fake"))
        #expect(engine.gamesOnline == ["Fake"])
        game.disconnect()
        #expect(engine.gamesOnline.isEmpty)
    }

    @Test func aGameStaysOnlineThroughARefusedConnect() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        let game = try #require(try engine.connect("Fake"))
        // The engine refuses a connect with `error: …` and changes nothing: the game is still connected
        game.reconnect(to: engine.profiles.first)
        #expect(game.connection == .error("already connected"))
        #expect(engine.gamesOnline == ["Fake"])
    }

    @Test func theGamesOnlineAreToldAsTheyChange() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        var told: [[String]] = []
        engine.onGamesOnline = { told.append($0) }
        let game = try #require(try engine.connect("Fake"))
        game.reconnect(to: engine.profiles.first)
        game.disconnect()
        game.reconnect(to: engine.profiles.first)
        try engine.close("Fake")
        #expect(told == [[], ["Fake"], [], ["Fake"], []])
    }

    @Test func theEnginesAnswersToSavesAreTold() throws {
        let engine = try makeEngine()
        var answers = 0
        engine.onSaveAnswered = { answers += 1 }
        engine.engineStatus("save", value: "saved")
        engine.engineStatus("save", value: "not saved: Fake did not close")
        engine.engineStatus("fontFamily", value: "Menlo")
        #expect(answers == 2)
    }

    @Test func whetherTheEngineRunsIsToldAtOnceAndAsItStarts() throws {
        let fresh = try freshDefaults()
        defer { forget(fresh) }
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: FakeEngineControl(host: nil),
            settings: AppSettings(store: MemorySettingsStore()), defaults: fresh.defaults,
            startEngine: { _ in false })
        var told: [Bool] = []
        engine.onRunning = { told.append($0) }
        engine.start()
        #expect(told == [false])
        engine.profilesChanged()
        #expect(told == [false, true])
    }

    @Test func theGamesAlreadyOnlineAreToldAtOnce() throws {
        let engine = try makeEngine()
        try engine.save(Profile(name: "Fake", host: "fake.example"), password: nil)
        _ = try #require(try engine.connect("Fake"))
        var told: [[String]] = []
        engine.onGamesOnline = { told.append($0) }
        #expect(told == [["Fake"]])
    }
}
