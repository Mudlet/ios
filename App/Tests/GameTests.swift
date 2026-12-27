import Foundation
import MudletCore
import MudletCoreTesting
import Observation
import SwiftUI
import Synchronization
import Testing

@testable import Mudlet

struct ConnectionTests {
    @Test func theStatusIsRead() {
        #expect(Connection(status: "connecting game.org:23") == .connecting(address: "game.org:23"))
        #expect(Connection(status: "connected") == .connected)
        #expect(Connection(status: "disconnected") == .disconnected)
        #expect(Connection(status: "error: host not found") == .error("host not found"))
    }
}

struct InputRequestTests {
    @Test func aScriptsLineAndALabelsFocusAreTakenTogetherWhicheverComesFirst() {
        typealias Request = InputLine.Request
        #expect(Request.taking(line: "look", focus: false, current: nil) == .commandLine("look"))
        #expect(Request.taking(line: "look", focus: true, current: nil) == .picked("look"))
        #expect(Request.taking(line: nil, focus: true, current: nil) == .focus)
        #expect(
            Request.taking(line: nil, focus: true, current: .commandLine("look")) == .picked("look"),
            "the focus after the line keeps the line")
        #expect(
            Request.taking(line: nil, focus: false, current: .commandLine("look")) == .commandLine("look"),
            "nothing new leaves the request as it is")
        #expect(
            Request.taking(line: nil, focus: true, current: .typed("n")) == .typed("n"),
            "a request that gives the focus already is kept")
        #expect(
            Request.taking(line: nil, focus: true, current: .picked("north")) == .picked("north"),
            "a request that gives the focus already is kept")
        #expect(
            Request.taking(line: "look", focus: false, current: .focus) == .picked("look"),
            "the line after the focus keeps the focus")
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
        #expect(game.banner == .lost)

        game.reconnect(to: engine.profiles.first)
        #expect(game.banner == nil)
        #expect(game.connection == .connected)
    }

    @Test func aLinkThatSendsGmcpWhileItIsOffSaysWhyNothingWasSent() throws {
        let (_, game) = try connectedGame()
        let fake = try #require(game.engine as? FakeEngine)
        #expect(game.whyLinkSentNothing() == String(localized: .linkGmcpNotAgreed))
        // A connect the engine could not do leaves the game connected
        game.status("connection", value: "error: no address")
        #expect(game.whyLinkSentNothing() == String(localized: .linkGmcpNotAgreed))
        // As a script turns it off, which the app is not told of
        fake.configValues[AppSetting.gmcp.key] = .bool(false)
        #expect(game.whyLinkSentNothing() == String(localized: .linkGmcpOff))
        fake.configValues[AppSetting.gmcp.key] = .bool(true)
        game.disconnect()
        #expect(game.whyLinkSentNothing() == String(localized: .linkGmcpNotConnected))
    }

    @Test(arguments: [true, false])
    func theSecurePortsAnswerEndsTheConnectionWithNoBanner(_ accept: Bool) throws {
        let (engine, game) = try connectedGame()
        let fake = try #require(game.engine as? FakeEngine)
        fake.secureOffer = true
        try game.answerSecureOffer(accept)
        #expect(game.connection == .disconnected)
        #expect(game.banner == nil)

        // An answer the engine refused leaves the connection, whose end is then a drop
        game.reconnect(to: engine.profiles.first)
        #expect(throws: EngineRefusal.self) { try game.answerSecureOffer(accept) }
        #expect(game.connection == .connected)
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("quit")
        #expect(game.banner == .lost)
    }

    @Test func theErrorConsoleKeepsWhatTheEngineAddsWhileTheLibraryIsClosed() throws {
        let (_, game) = try connectedGame()
        let fake = try #require(game.engine as? FakeEngine)
        fake.addError("attempt to index a nil value")
        #expect(game.errors.entries.map(\.message) == ["attempt to index a nil value"])
        #expect(game.errors.unseen == 1, "for the library's count of errors not seen")
        let one = try #require(ErrorConsoleView.announcement(game.errors.entries))
        #expect(one.contains("attempt to index a nil value"))
        fake.addError("no such table")
        #expect(ErrorConsoleView.announcement(game.errors.entries) == "2 new errors, the last: no such table")
        #expect(ErrorConsoleView.announcement([]) == nil)
        game.errors.clear()
        #expect(game.errors.entries.isEmpty)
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

    // With the profile's Reconnect automatically on, a drop is Mudlet reconnecting, which the player can stop
    @Test func aDropWithReconnectAutomaticallyCanBeStopped() throws {
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Fake", host: "fake.example", autoReconnect: true)])
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        let game = try #require(try engine.connect("Fake"))
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("quit")
        #expect(game.banner == .reconnecting)
        game.disconnect()
        #expect(game.banner == nil, "Stop ends Mudlet's retries and the banner with them")
    }

    // The switcher reads each open game's state as its banner does, not the raw status, which says disconnected while
    // Mudlet reconnects; and asks before closing a game Mudlet is reconnecting, as Android's sheet does
    @Test func theSwitcherReadsTheStateTheBannerShows() throws {
        let control = FakeEngineControl(
            host: nil, profiles: [Profile(name: "Fake", host: "fake.example", autoReconnect: true)])
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        let game = try #require(try engine.connect("Fake"))
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("quit")
        let open = try #require(engine.openGames.game("Fake"))
        #expect(open.connection == "disconnected")
        #expect(engine.connectionState(of: open) == .reconnecting)
        #expect(engine.connectionState(of: open).live, "closing it would stop Mudlet reconnecting")
        game.disconnect()
        #expect(engine.connectionState(of: open) == .disconnected)
        #expect(!engine.connectionState(of: open).live)
    }

    @Test func thePlayersDisconnectShowsNoBanner() throws {
        let (_, game) = try connectedGame()
        game.disconnect()
        #expect(game.connection == .disconnected)
        #expect(game.banner == nil)
    }

    /// The lag comes with each prompt, and the game screen reads the colours: told of both, it was made again each time
    @Test func aStatusTellsOnlyThoseThatReadIt() throws {
        let (_, game) = try connectedGame()
        let told = Mutex<[String]>([])
        func read(_ name: String) {
            withObservationTracking {
                _ = game.statuses[name]
            } onChange: {
                told.withLock { $0.append(name) }
            }
        }
        read("consoleColors")
        read("lag")
        read("timeStamps")
        game.status("lag", value: "0.12 0.05")
        #expect(told.withLock { $0 } == ["lag"])
        game.status("timeStamps", value: "true")
        #expect(told.withLock { $0 } == ["lag", "timeStamps"])
        read("lag")
        game.status("lag", value: "0.12 0.05")
        #expect(told.withLock { $0 } == ["lag", "timeStamps"], "said again as it was")
        game.status("consoleColors", value: "#000000 #c0c0c0")
        #expect(told.withLock { $0 } == ["lag", "timeStamps", "consoleColors"], "it is told of its own still")
    }

    @Test func timeStampsShowAsTheEngineSaysAndEachLineKeepsItsTime() throws {
        let (engine, game) = try connectedGame()
        let session = try #require((engine.control as? FakeEngineControl)?.session("Fake"))
        session.now = { 1234 }
        #expect(!game.timeStampsShown)
        try session.setTimeStamps(true)
        #expect(game.timeStampsShown)
        game.engine.send("Ann")
        #expect(game.lines.last?.time == 1234)
        session.play(.tail("> "))
        #expect(game.tailLine?.time == 1234)
        try session.setTimeStamps(false)
        #expect(!game.timeStampsShown)
    }

    @Test func aLinkIsAskedAboutAgainOnceTheEngineSaysItChangedAndFollowed() throws {
        let (_, game) = try connectedGame()
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.links.request(1)
        #expect(game.links.info(1)?.tooltip == "Go north")
        let changes = game.links.changes
        game.linksChanged([1])
        #expect(game.links.changes == changes + 1)
        #expect(!game.links.follow(2, item: 1))
        #expect(game.lines.contains { $0.text == "The Square" })
    }

    @Test func newTextIsAnnouncedOnceItStopsComing() async throws {
        let (_, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.engine.send("Ann")
        game.engine.sendHidden("secret")
        game.engine.send("look")
        await game.linesRead()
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
        await game.linesRead()
        #expect(said.count == 1)
        let spoken = try #require(said.first)
        // The count first, then the last three lines alone
        #expect(!spoken.hasPrefix("The Square"))
        #expect(spoken.hasSuffix("HP:100 MP:50 > "))
        #expect(spoken.components(separatedBy: "\n").count == GameSession.burstTail)
    }

    @Test func whatTheGameConcealsIsNotSaid() async throws {
        let (_, game) = try connectedGame()
        try #require(game.engine as? FakeEngine).links[7] = ConsoleLink(concealed: true)
        var said: [String] = []
        game.announcer = { said.append($0) }
        let line = FakeText("The answer is ").plus("north", attributes: .concealed).plus(", or ").plus("south", link: 7)
        game.line(line.text, runs: line.runs, isPrompt: false, time: 0, lineId: 0)
        await game.linesRead()
        #expect(said == ["The answer is      , or      "])

        // Concealed between its coming and its being said
        game.line("north", runs: [ColorRun(start: 0, length: 5, link: 8)], isPrompt: false, time: 0, lineId: 0)
        try #require(game.engine as? FakeEngine).links[8] = ConsoleLink(concealed: true)
        game.linksChanged([8])
        await game.linesRead()
        #expect(said.count == 1)

        // Nor counted, and what is not said is no line read, which a script's speech of it would be taken to echo
        for _ in 0..<3 { game.line("Seen", runs: [], isPrompt: false, time: 0, lineId: 0) }
        let hidden = FakeText("").plus("north", attributes: .concealed)
        for _ in 0..<3 { game.line(hidden.text, runs: hidden.runs, isPrompt: false, time: 0, lineId: 0) }
        await game.linesRead()
        #expect(said.last == "Seen\nSeen\nSeen")
        #expect(game.scriptSpeech("north"))
        #expect(said.last == "north")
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
        await game.linesRead()
        #expect(!said.joined().contains("Huh?"))
    }

    @Test func aScreenLeavingKeepsAnotherScreensAnnouncer() async throws {
        let (_, game) = try connectedGame()
        var said: [String] = []
        let first = UUID()
        let second = UUID()
        game.setAnnouncer({ said.append("first: " + $0) }, screen: first)
        game.setAnnouncer({ said.append("second: " + $0) }, screen: second)
        game.setAnnouncer(nil, screen: second)
        game.engine.send("look")
        await game.linesRead()
        #expect(said.count == 1)
        #expect(said.allSatisfy { $0.hasPrefix("first: ") })
        game.setAnnouncer(nil, screen: first)
        #expect(game.announcer == nil)
    }

    @Test func theConsoleKeepsTheGamesScrollbackLengthAndEachLineItsNumber() {
        let engine = FakeEngine()
        engine.configValues[AppSetting.consoleBufferSize.key] = .double(3000)
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        game.readSettings()
        let added = 3000 + ScrollbackTrim.batch + 1
        for n in 0..<added {
            game.line("line \(n).", runs: [], isPrompt: false, time: 0, lineId: Int64(n + 1))
        }
        #expect(game.lines.count == 3000)
        #expect(game.linesAdded == added)
        #expect(game.lines.first?.id == added - 3000)
        #expect(game.lines.first?.text == "line \(added - 3000).")
        #expect(game.lines.last?.text == "line \(added - 1).")

        // A script's edit of a line dropped since changes none kept
        game.lineUpdated(1, text: "edited", runs: [], isPrompt: false, deleted: false)
        #expect(!game.lines.contains { $0.text == "edited" })
        // A search finds a kept line by the number it has had since it came
        var search = ConsoleSearch(query: "line \(added - 3000).")
        let searched = SearchedLines(game.lines, linesAdded: game.linesAdded)
        search.step(searched.texts, linesAdded: searched.linesAdded, up: true)
        #expect(search.found == added - 3000)

        // A lower length drops what it no longer keeps as the settings are read again
        engine.configValues[AppSetting.consoleBufferSize.key] = .double(2000)
        game.readSettings()
        #expect(game.lines.count == 2000)
        #expect(game.lines.first?.id == added - 2000)
    }

    @Test func aLineAScriptDeletesLeavesEveryOtherLineItsNumber() {
        let game = GameSession(name: "Fake", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()))
        for n in 0..<5 {
            game.line("line \(n).", runs: [], isPrompt: false, time: 0, lineId: Int64(n + 1))
        }
        game.lineUpdated(3, text: "", runs: [], isPrompt: false, deleted: true)
        #expect(game.lines.map(\.id) == [0, 1, 3, 4])
        game.line("line 5.", runs: [], isPrompt: false, time: 0, lineId: 6)
        #expect(game.lines.last?.id == 5)

        var search = ConsoleSearch(query: "line 1.")
        let searched = SearchedLines(game.lines, linesAdded: game.linesAdded)
        #expect(searched.texts[2].isEmpty, "the deleted line keeps its number, holding no text")
        search.step(searched.texts, linesAdded: searched.linesAdded, up: true)
        #expect(search.found == 1)
        // An edit of a line after it still finds its own
        game.lineUpdated(4, text: "edited", runs: [], isPrompt: false, deleted: false)
        #expect(game.lines.first { $0.id == 3 }?.text == "edited")
    }

    @Test func aGameBehindAskingForThePlayerIsSaidOnceUntilSeen() {
        let games = OpenGames(appActive: true)
        let alerts = GameAlerts(games: games, poster: AppEngineTests.PostedNotifications(), withText: { false })
        games.opened("Behind", state: .loaded)
        games.opened("Shown", state: .loaded)
        games.setFront("Shown")
        let behind = GameSession(
            name: "Behind", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()), openGames: games)
        var said: [String] = []
        behind.saysAloud = { said.append($0) }
        behind.attention(0)
        behind.attention(0)
        #expect(said == ["New activity in Behind"])
        games.setFront("Behind")
        games.setFront("Shown")
        behind.attention(0)
        #expect(said == ["New activity in Behind", "New activity in Behind"], "seen, so said again")
        games.setFront("Behind")
        games.setFront("Shown")
        alerts.appState(active: false)
        behind.attention(0)
        #expect(said.count == 2, "VoiceOver says nothing in the background")
    }

    @Test func theGameInFrontAskingForThePlayerIsNotSaid() {
        let games = OpenGames(appActive: false)
        games.opened("Shown", state: .loaded)
        games.setFront("Shown")
        let shown = GameSession(
            name: "Shown", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()), openGames: games)
        var said: [String] = []
        shown.saysAloud = { said.append($0) }
        shown.attention(0)
        #expect(games.game("Shown")?.attention == true, "kept for when the app comes back")
        #expect(said.isEmpty)
    }

    @Test func aSwitchToAGameSaysItsNameAndStateOnce() {
        let game = GameSession(name: "Aardwolf", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()))
        #expect(game.appeared(state: .connected) == nil, "shown with no switch, as on opening it or coming back to it")
        game.switchedTo = true
        #expect(game.appeared(state: .connected) == "Aardwolf, Connected")
        #expect(game.appeared(state: .connected) == nil, "said once")
    }

    @Test func aSwitchToAGameWhoseStateIsNotKnownYetSaysNothing() {
        let game = GameSession(name: "Aardwolf", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()))
        game.switchedTo = true
        #expect(game.appeared(state: nil) == nil)
        #expect(game.appeared(state: .connected) == nil, "the switch was the one before")
    }

    @Test func whatTheEngineSaysOfTheScriptsWindowsReachesTheGameScreen() {
        let game = GameSession(name: "Fake", engine: FakeEngine(), app: AppSettings(store: MemorySettingsStore()))
        let chat = ScriptWindowInfo(
            name: "chat", kind: WindowKind.miniConsole, visible: true, shown: true,
            console: ScriptWindowInfo.Console(columns: 50, rows: 6))
        let area = MainArea(size: Size(width: 800, height: 600), grid: Size(width: 80, height: 30))
        let bar = ButtonBar(id: 1, name: "moves", place: "top", buttons: [BarButton(id: 2, name: "look")])
        let command = AddonCommandInfo(id: 3, package: "Fake UI", name: "Show the chat", onMenu: true)
        let binding = KeyBinding(key: 65)
        game.windows([chat], labels: [], textBoxes: [])
        game.windowText("chat", text: WindowText(rows: [WindowText.Row(text: "hi")]))
        game.mainArea(area)
        game.windowCommandLine("chat", text: "say ")
        game.buttonBars([bar])
        game.commands([command])
        game.keyBindings([binding])
        let windows = game.scriptWindows
        #expect(windows.state.windows == [chat])
        #expect(windows.texts["chat"]?.rows.map(\.text) == ["hi"])
        #expect(windows.state.mainArea == area)
        #expect(windows.commandLines["chat"] == "say ")
        #expect(windows.buttonBars == [bar])
        #expect(windows.commands == [command])
        #expect(windows.keyBindings == [binding])
        #expect(game.keyBindings == [binding], "the movement pad's too")
    }

    @Test func theEnginesAnswersOfPackagesReachThePackageManager() throws {
        let engine = FakeEngine()
        let game = GameSession(
            name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()),
            repositoryFetch: AppEngine.noRepository)
        engine.frontend = game
        let mapper = PackageInfo(name: "generic_mapper", title: "Generic Mapper")
        engine.packageStore.files["generic_mapper.mpackage"] = mapper
        game.packages.ask()
        #expect(game.packages.packages == [])

        #expect(game.packages.install("/elsewhere/generic_mapper.mpackage"))
        #expect(game.packages.installing.isEmpty, "answered")
        #expect(game.packages.notices == [.installed(file: "generic_mapper.mpackage", result: .installed, error: "")])
        #expect(game.packages.packages == [mapper], "listed again on packagesChanged")
    }

    @Test func aDownloadedPackagesFolderGoesOnceTheEngineAnswers() throws {
        let engine = FakeEngine()
        let game = GameSession(
            name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()),
            repositoryFetch: AppEngine.noRepository)
        engine.frontend = game
        engine.packageStore.files["generic_mapper.mpackage"] = PackageInfo(name: "generic_mapper", title: "Mapper")
        let picked = FileManager.default.temporaryDirectory.appending(path: "generic_mapper.mpackage")
        try Data("zip".utf8).write(to: picked)
        defer { try? FileManager.default.removeItem(at: picked) }
        let copy = try PackageRepository.copyIn(picked, to: GameSession.packageDownloads)
        let folder = copy.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(game.packages.install(copy.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path), "removed when the engine answered")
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
        lines.map {
            Mudlet.ConsoleLine(id: $0.id, text: $0.text, runs: [], isPrompt: false, lineId: Int64($0.id + 1), time: 0)
        }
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
