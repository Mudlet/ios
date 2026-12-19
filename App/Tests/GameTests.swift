import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

struct ConnectionTests {
    @Test func theStatusIsRead() {
        #expect(Connection(status: "connecting game.org:23") == .connecting(address: "game.org:23"))
        #expect(Connection(status: "connected") == .connected)
        #expect(Connection(status: "disconnected") == .disconnected)
        #expect(Connection(status: "error: host not found") == .error("host not found"))
    }

    @Test func theBannerFollowsTheConnection() {
        let connecting = Connection.connecting(address: "g:23")
        #expect(ConnectionBanner.after(.connected, .disconnected, shown: nil, playerDisconnected: false) == .dropped)
        #expect(ConnectionBanner.after(.connected, .disconnected, shown: nil, playerDisconnected: true) == nil)
        let failed = ConnectionBanner.after(connecting, .disconnected, shown: nil, playerDisconnected: false)
        #expect(failed == .failedToConnect)
        #expect(
            ConnectionBanner.after(connecting, .error("no"), shown: nil, playerDisconnected: false) == .error("no"))
        #expect(ConnectionBanner.after(.disconnected, connecting, shown: .dropped, playerDisconnected: false) == nil)
        #expect(
            ConnectionBanner.after(.error("no"), .disconnected, shown: .error("no"), playerDisconnected: false)
                == .error("no"))
    }
}

@MainActor
struct GameSessionTests {
    private func connectedGame() throws -> (AppEngine, GameSession) {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil, profiles: [Profile(name: "Fake", host: "fake.example")])
        let engine = AppEngine(
            passwords: passwords, control: control, settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        let game = try #require(try engine.connect("Fake"))
        return (engine, game)
    }

    @Test func theGameClosingTheConnectionIsADrop() throws {
        let (engine, game) = try connectedGame()
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("quit")
        #expect(game.connection == .disconnected)
        #expect(game.banner == .dropped)

        game.reconnect(to: engine.profiles.first)
        #expect(game.banner == nil)
        #expect(game.connection == .connected)
    }

    @Test func aSavedReplayIsSharedOnlyWhileNoneRecords() throws {
        let (_, game) = try connectedGame()
        #expect(game.shareableReplay == nil)
        game.replayRecording(true, file: "")
        #expect(game.shareableReplay == nil)
        game.replayRecording(false, file: "2026-11-18#04-05-06.dat")
        #expect(game.shareableReplay == "2026-11-18#04-05-06.dat")
        game.replayRecording(true, file: "2026-11-18#04-05-06.dat")
        #expect(game.shareableReplay == nil)
    }

    @Test func thePlayersDisconnectShowsNoBanner() throws {
        let (_, game) = try connectedGame()
        game.disconnect()
        #expect(game.connection == .disconnected)
        #expect(game.banner == nil)
    }

    @Test func newTextIsAnnouncedOnceItStopsComing() async throws {
        let (_, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("look")
        try await Task.sleep(for: .milliseconds(400))
        #expect(said.count == 1)
        #expect(said.first?.contains("A fountain splashes here.") == true)
    }

    @Test func aBurstIsSaidAsItsCountAndItsLastLines() async throws {
        let (_, game) = try connectedGame()
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        var said: [String] = []
        game.announcer = { said.append($0) }
        for _ in 0..<3 { game.engine.send("look") }
        try await Task.sleep(for: .milliseconds(600))
        #expect(said.count == 1)
        let spoken = try #require(said.first)
        // The count first, then the last three lines alone
        #expect(!spoken.hasPrefix("The Square"))
        #expect(spoken.hasSuffix("HP:100 MP:50 > "))
        #expect(spoken.components(separatedBy: "\n").count == GameSession.burstTail)
    }

    @Test func aLineAScriptGagsIsNotSaid() async throws {
        let (_, game) = try connectedGame()
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.engine.send("nonsense")
        let huh = try #require(game.lines.last { $0.text == "Huh?" })
        game.lineUpdated(huh.lineId, text: "", runs: [], isPrompt: false, deleted: true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!said.joined().contains("Huh?"))
    }

}

struct InputLineKeyTests {
    // UIKit's arrow keys carry the number pad's flag, and with it alone they are still unmodified
    @Test func anArrowsNumberPadFlagIsNoModifier() {
        #expect(InputLine.unmodified([]))
        #expect(InputLine.unmodified(.numericPad))
        #expect(InputLine.unmodified([.numericPad, .capsLock]))
        #expect(!InputLine.unmodified([.numericPad, .command]))
        #expect(!InputLine.unmodified(.shift))
        #expect(!InputLine.unmodified(.option))
        #expect(!InputLine.unmodified(.control))
    }

    // ⌘↓ is Jump to newest, with the number pad's flag UIKit gives an arrow; ⌘⇧↓ is the field's selection
    @Test func commandAloneIsJumpToNewestsModifier() {
        #expect(InputLine.commandAlone(.command))
        #expect(InputLine.commandAlone([.command, .numericPad, .capsLock]))
        #expect(!InputLine.commandAlone([]))
        #expect(!InputLine.commandAlone(.numericPad))
        #expect(!InputLine.commandAlone([.command, .shift]))
        #expect(!InputLine.commandAlone([.command, .option]))
        #expect(!InputLine.commandAlone([.command, .control]))
    }
}

struct SearchedLinesTests {
    private func lines(_ lines: [(id: Int, text: String)]) -> [Mudlet.ConsoleLine] {
        lines.map { Mudlet.ConsoleLine(id: $0.id, text: $0.text, runs: [], isPrompt: false, lineId: Int64($0.id + 1)) }
    }

    private func step(_ search: inout ConsoleSearch, _ lines: SearchedLines, up: Bool) {
        search.step(lines.texts, linesAdded: lines.linesAdded, up: up)
    }

    @Test func theLineFoundIsNotFoundAgainAfterALineAboveItIsDeleted() {
        let before = SearchedLines(
            lines([(2, "a troll"), (3, "a troll's club"), (4, "a fountain")]), linesAdded: 5)
        var search = ConsoleSearch(query: "TROLL")
        step(&search, before, up: true)
        #expect(search.found == 3)
        // The lines kept start at 2, not 0: a line is found by its id, not its place among them
        #expect(before.text(ofLine: 3) == "a troll's club")
        #expect(before.text(ofLine: 1) == nil)
        #expect(before.text(ofLine: 5) == nil)

        let after = SearchedLines(lines([(3, "a troll's club"), (4, "a fountain")]), linesAdded: 5)
        step(&search, after, up: true)
        #expect(search.exhausted)
        #expect(search.found == 3)
    }

    @Test func aDeletedLineKeepsItsPlaceSoTheNextStepGoesPastIt() {
        let before = SearchedLines(
            lines([(0, "a troll"), (1, "a fountain"), (2, "a troll waves")]), linesAdded: 3)
        var search = ConsoleSearch(query: "troll")
        step(&search, before, up: true)
        #expect(search.found == 2)

        let after = SearchedLines(lines([(0, "a troll"), (2, "a troll waves")]), linesAdded: 3)
        #expect(after.texts == ["a troll", "", "a troll waves"])
        step(&search, after, up: true)
        #expect(search.found == 0)
        #expect(search.matchingLines(after.texts) == 2)
        #expect(after.text(ofLine: 2) == "a troll waves")
        #expect(after.text(ofLine: 3) == nil)
    }

    @Test func noLinesAreNoTexts() {
        let none = SearchedLines([], linesAdded: 7)
        #expect(none.texts.isEmpty)
        #expect(none.linesAdded == 7)
    }
}

// The console pulses blinking text only while the game's "Blinking text" is on; a game added in the app is given the
// app's settings as it loads
@MainActor
struct BlinkingTextTests {
    @Test func theGamesBlinkingTextIsReadFromMudlet() {
        let engine = FakeEngine()
        engine.configValues[AppSetting.blinkText.key] = .bool(false)
        let app = AppSettings(store: MemorySettingsStore())
        app.set(AppSetting.blinkText, true)
        let game = GameSession(name: "Fake", engine: engine, app: app)
        game.readSettings()
        #expect(!game.blinkText, "Mudlet's off, not the app's on")
        engine.configValues[AppSetting.blinkText.key] = .bool(true)
        game.status("connection", value: "connected")
        #expect(game.blinkText, "read again as the connection changes")
    }

    @Test func aChangeInTheGamesSettingsShowsAtOnce() throws {
        let engine = FakeEngine()
        engine.configValues[AppSetting.blinkText.key] = .bool(false)
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        game.readSettings()
        try game.settings.change(AppSetting.blinkText, to: true)
        #expect(game.blinkText)
    }

    @Test func aGameAddedInTheAppIsGivenTheAppsSettingsAsItLoads_andKnowsWhenItIsConnected() {
        let engine = FakeEngine()
        engine.configValues[AppSetting.blinkText.key] = .bool(false)
        let app = AppSettings(store: MemorySettingsStore())
        app.set(AppSetting.blinkText, true)
        app.setAwaitsDefaults("Fake", true)
        let game = GameSession(name: "Fake", engine: engine, app: app)
        game.status("profile", value: "Fake starting")
        #expect(engine.configValues[AppSetting.blinkText.key] == .bool(false), "not loaded yet")
        #expect(app.awaitsDefaults("Fake"))
        game.status("profile", value: "Fake loaded")
        #expect(engine.configValues[AppSetting.blinkText.key] == .bool(true))
        #expect(game.blinkText)
        #expect(!app.awaitsDefaults("Fake"))
        game.status("connection", value: "connected")
        #expect(game.settings.isConnected)
        game.status("connection", value: "disconnected")
        #expect(!game.settings.isConnected)
    }
}
