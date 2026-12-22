import Foundation
import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

// Playing through Mudlet on a PC, as the screens use it, against a PC that says what the test has it say
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteGameTests {
    private let secrets = MemorySecrets()
    private let screen = UUID()

    private func remote(_ pc: ScriptedPC, ready: Bool = true) -> RemoteGame {
        var timing = RemoteLink.Timing()
        timing.retry = { _ in .milliseconds(1) }
        let play = RemotePlay(passwords: PasswordStore(items: secrets), timing: timing) { _ in pc }
        return RemoteGame(play: play, settings: AppSettings(store: MemorySettingsStore())) { ready }
    }

    private func until(_ holds: () -> Bool) async throws {
        while !holds() { try await Task.sleep(for: .milliseconds(1)) }
    }

    @Test func onlyAPairingLinkPairs() {
        let remote = remote(ScriptedPC([]))
        #expect(remote.pair(link: "https://www.mudlet.org/") == String(localized: .remotePairInvalid))
        #expect(remote.play.pairing == nil)
        #expect(remote.pair(link: "Here it is: \(ScriptedPC.link)\n") == nil)
        #expect(remote.play.pairing != nil)
        secrets.failing = SecretItemsError(status: -1)
        #expect(remote.pair(link: ScriptedPC.link) == String(localized: .remotePairNotKept))
    }

    // What an earlier install left is still in the Keychain, and still to be emptied
    @Test func nothingIsReadOrKeptBeforeTheKeychainIsThisInstalls() {
        #expect(remote(ScriptedPC([])).pair(link: ScriptedPC.link) == nil)
        let remote = remote(ScriptedPC([]), ready: false)
        remote.start(for: screen)
        #expect(remote.play.pairing == nil)
        #expect(remote.pair(link: ScriptedPC.link) == String(localized: .remotePairNotReady))
    }

    // The app's own, over the real library: it reaches for no PC, as no screen shows it
    @Test func theAppsTakesAPairingOnceTheInstallHasRun() throws {
        let suite = "test-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: FakeEngineControl(host: nil),
            settings: AppSettings(store: MemorySettingsStore()), defaults: defaults)
        #expect(engine.remoteGame.pair(link: ScriptedPC.link) == String(localized: .remotePairNotReady))
        engine.start()
        #expect(engine.remoteGame.pair(link: ScriptedPC.link) == nil)
        #expect(!secrets.items.isEmpty)
        #expect(engine.remoteGame === engine.remoteGame)
    }

    @Test func aLineGoesOnlyOnceAllMissedHasCome() async throws {
        let pc = ScriptedPC([[ScriptedPC.hello(), ScriptedPC.line(1, "Welcome")]])
        let remote = remote(pc)
        #expect(!remote.send("look"), "with no PC")
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        defer { remote.stop(for: screen) }
        try await until { remote.game?.lines.count == 1 }
        #expect(!remote.send("look"))
        #expect(!remote.sendHidden("secret"))
        #expect(remote.problem == String(localized: .remoteNotSentYet))
        #expect(remote.history.isEmpty)
        #expect(remote.profileOpen == nil)
        pc.say(ScriptedPC.status("sendError", "an old one"))
        pc.say(ScriptedPC.status("profile", "Fake loaded"))
        try await until { remote.game?.statuses["profile"] != nil }
        #expect(remote.problem == String(localized: .remoteNotSentYet), "not the old refusal")
        pc.say(ScriptedPC.synced(1))
        try await until { remote.play.isCaughtUp }
        #expect(remote.problem == nil)
        #expect(remote.profileOpen == true)
        #expect(remote.send("look"))
        #expect(pc.heard.last?.contains("look") == true)
        pc.say(#"{"t":"error","message":"no game"}"#)
        try await until { remote.problem != nil }
        #expect(remote.problem == String(localized: .remoteRefused("no game")))
        // What the player does next puts it away
        #expect(remote.send("look"))
        #expect(remote.problem == nil)
        #expect(remote.send("north"))
        #expect(remote.history == ["north", "look"])
        #expect(remote.sendHidden("secret"))
        #expect(pc.heard.last?.contains(#""sendHidden""#) == true)
        #expect(remote.history == ["north", "look"], "no password")
        pc.say(#"{"t":"error","message":"no game"}"#)
        try await until { remote.problem != nil }
        remote.connect()
        #expect(remote.problem == nil)
        #expect(pc.heard.last?.contains(#""connect""#) == true)
        remote.disconnect()
        #expect(pc.heard.last?.contains(#""disconnect""#) == true)
        pc.say(ScriptedPC.status("profile", "Fake closed"))
        try await until { remote.profileOpen == false }
    }

    @Test func aRestartedMudletIsMarkedAndIsNoLostConnection() async throws {
        let connected = ScriptedPC.status("connection", "connected")
        let pc = ScriptedPC([
            [
                ScriptedPC.hello(), ScriptedPC.line(1, "before"),
                #"{"t":"tail","text":"> ","runs":[],"prompt":true,"time":7}"#, connected, ScriptedPC.synced(1),
            ],
            [
                ScriptedPC.hello("pc-2"), #"{"t":"gap","skipped":3}"#, ScriptedPC.line(4, "after"),
                ScriptedPC.status("connection", "disconnected"), ScriptedPC.synced(4),
            ],
            [ScriptedPC.hello("pc-3"), ScriptedPC.status("connection", "error: no host"), ScriptedPC.synced(0)],
        ])
        let remote = remote(pc)
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        defer { remote.stop(for: screen) }
        try await until { remote.play.isCaughtUp }
        let game = try #require(remote.game)
        #expect(game.connectionState == .connected)
        pc.drop()
        try await until { game.lines.last?.text == "after" && remote.play.isCaughtUp }
        #expect(remote.game === game)
        #expect(
            game.lines.map(\.text) == [
                "before", String(localized: .remoteNewRun), String(localized: .remoteLinesMissed(3)), "after",
            ])
        #expect(game.takenTail == 1, "the prompt's number is the new run's line's")
        #expect(game.connectionState == .disconnected, "not lost")
        pc.say(ScriptedPC.status("connection", "connected"))
        try await until { game.online }
        pc.drop()
        try await until { game.connectionState == .failed(reason: "no host") }
        #expect(!game.online, "the button is to connect it")
    }

    @Test func anotherGameInFrontOfThePCIsNoLostConnection() async throws {
        let pc = ScriptedPC([
            [
                ScriptedPC.hello(), ScriptedPC.status("profile", "One loaded"),
                ScriptedPC.status("connection", "connected"), ScriptedPC.synced(0),
            ]
        ])
        let remote = remote(pc)
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        defer { remote.stop(for: screen) }
        try await until { remote.play.isCaughtUp }
        let game = try #require(remote.game)
        #expect(game.bringsNews())
        #expect(remote.gameInFront == "One")
        #expect(game.gamesInFront == 0, "what was typed before the first is told stays")
        pc.say(ScriptedPC.status("profile", "Two loaded"))
        pc.say(ScriptedPC.status("connection", "disconnected"))
        try await until { game.statuses["connection"] == "disconnected" }
        #expect(game.connectionState == .disconnected)
        #expect(game.gamesInFront == 1)
        pc.say(ScriptedPC.status("profile", "Two closed"))
        pc.say(ScriptedPC.status("profile", "Two loaded"))
        // Desktop sends its statuses by their names as a channel starts, so the connection's first
        pc.say(ScriptedPC.status("connection", "connected"))
        pc.say(ScriptedPC.status("connection", "disconnected"))
        try await until { game.connectionState == .lost }
        pc.say(ScriptedPC.status("profile", "One loaded"))
        try await until { game.statuses["profile"] == "One loaded" }
        #expect(game.connectionState == .disconnected)
        // Connected as the game before was, of which nothing is said, and then dropped
        pc.say(ScriptedPC.status("connection", "connected"))
        pc.say(ScriptedPC.status("profile", "Two loaded"))
        try await until { game.statuses["profile"] == "Two loaded" && remote.play.engine?.frontJustChanged == false }
        pc.say(ScriptedPC.status("connection", "disconnected"))
        try await until { game.statuses["connection"] == "disconnected" }
        #expect(game.connectionState == .lost)
        pc.drop()
        try await until { remote.play.state != .attached }
        #expect(!game.bringsNews())
        #expect(game.gamesInFront == 3, "One and Two again, but not Two closed and opened")
        #expect(remote.gameInFront == nil)
    }

    // Mudlet sends the two statuses together, so the channel ended between them
    @Test func aChannelLostAsAnotherGameComesToTheFrontIsNoLostConnection() async throws {
        let pc = ScriptedPC([
            [
                ScriptedPC.hello(), ScriptedPC.status("connection", "connected"),
                ScriptedPC.status("profile", "One loaded"), ScriptedPC.synced(0),
            ],
            [
                ScriptedPC.hello(), ScriptedPC.status("connection", "disconnected"),
                ScriptedPC.status("profile", "Two loaded"), ScriptedPC.synced(0),
            ],
        ])
        pc.answersPings = false
        let remote = remote(pc)
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        defer { remote.stop(for: screen) }
        try await until { remote.play.isCaughtUp }
        let game = try #require(remote.game)
        pc.say(ScriptedPC.status("profile", "Two loaded"))
        try await until { game.statuses["profile"] == "Two loaded" }
        pc.drop()
        try await until { game.statuses["connection"] == "disconnected" }
        #expect(game.connectionState == .disconnected)
    }

    @Test func aKeptPairingIsPlayedAtTheNextLaunch() {
        #expect(remote(ScriptedPC([])).pair(link: ScriptedPC.link) == nil)
        let remote = remote(ScriptedPC([]))
        secrets.failing = SecretItemsError(status: -1)
        remote.start(for: screen)
        #expect(remote.game == nil)
        #expect(remote.play.unread != nil)
        secrets.failing = nil
        remote.read()
        #expect(remote.game != nil)
        remote.stop(for: screen)
        #expect(remote.play.state == .stopped)
    }

    @Test func anotherPairingHasItsOwnGame() throws {
        let remote = remote(ScriptedPC([]))
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        defer { remote.stop(for: screen) }
        let game = try #require(remote.game)
        #expect(!remote.send("look"))
        #expect(remote.problem == String(localized: .remoteNotSent))
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        #expect(remote.problem == nil)
        #expect(remote.game !== game)
        #expect(remote.game?.engine === remote.play.engine)
    }

    @Test func eachFailureHasItsOwnWords() {
        let failures: [RemoteFailure] = [
            .noServer("why"), .noAnswer, .noPath, .notPaired, .wrongPC, .otherVersion, .ended, .replaced,
            .failed("why"),
        ]
        #expect(Set(failures.map(\.words)).count == failures.count)
        #expect(RemoteFailure.notPaired.words == String(localized: .remoteFailedNotPaired))
        #expect(RemoteFailure.otherVersion.words == String(localized: .remoteFailedVersion))
        #expect(RemoteFailure.noPath.words == String(localized: .remoteFailedNoPath))
        #expect(!RemoteFailure.failed("why").words.contains("why"))
        #expect(!RemoteFailure.noServer("why").words.contains("why"))
    }

    @Test func forgettingThePCTakesItsGameAway() {
        let remote = remote(ScriptedPC([]))
        #expect(remote.pair(link: ScriptedPC.link) == nil)
        remote.start(for: screen)
        #expect(remote.game != nil)
        secrets.failing = SecretItemsError(status: -1)
        #expect(!remote.forget())
        #expect(remote.game != nil)
        secrets.failing = nil
        #expect(remote.forget())
        #expect(remote.game == nil)
        #expect(secrets.items.isEmpty)
    }
}
