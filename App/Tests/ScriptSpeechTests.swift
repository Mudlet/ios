import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

// A script's speech said by VoiceOver, and a game line and speech of the same words read once: Android's
// ScreenReaderTest's script speech, against the fake engine, on a clock that stands still
@MainActor
struct ScriptSpeechTests {
    private func connectedGames(_ names: [String] = ["Fake"]) throws -> (AppEngine, [GameSession]) {
        let passwords = PasswordStore(items: MemorySecrets())
        let control = FakeEngineControl(host: nil, profiles: names.map { Profile(name: $0, host: "fake.example") })
        let engine = AppEngine(passwords: passwords, control: control)
        control.host = engine
        let games = try names.map { name in
            let game = try #require(try engine.connect(name))
            game.nowMs = { 1_000_000 }
            return game
        }
        return (engine, games)
    }

    private func connectedGame() throws -> (AppEngine, GameSession) {
        let (engine, games) = try connectedGames()
        return (engine, games[0])
    }

    @Test func withoutVoiceOverTheEnginesOwnVoiceSpeaks() throws {
        let (engine, _) = try connectedGame()
        #expect(!engine.speakForScripts("Hello"))
    }

    @Test func withVoiceOverTheSpeechIsAnnounced() throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        #expect(engine.speakForScripts("You feel hungry."))
        #expect(said == ["You feel hungry."])
    }

    @Test func theGameWhoseScreenShowsSaysIt() throws {
        let (engine, games) = try connectedGames(["First", "Second"])
        var said: [String] = []
        games[1].announcer = { said.append($0) }
        #expect(engine.speakForScripts("You feel hungry."))
        #expect(said == ["You feel hungry."])
    }

    @Test func aLineWaitingToBeReadIsSaidByTheSpeechInstead() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        #expect(engine.speakForScripts("a rat ARRIVES"))
        await game.linesRead()
        #expect(said == ["a rat ARRIVES"])
    }

    @Test func theSameLineAgainAfterSpeechTookItIsStillRead() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        #expect(engine.speakForScripts("a rat ARRIVES"))
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 1)
        await game.linesRead()
        #expect(said == ["a rat ARRIVES", "A rat arrives."])
    }

    @Test func theLinesWaitingBeforeTheOneSpokenAreReadFirst() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A cat leaves.", runs: [], isPrompt: false, time: 0, lineId: 0)
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 1)
        #expect(engine.speakForScripts("A rat arrives."))
        await game.linesRead()
        #expect(said == ["A cat leaves.\nA rat arrives."], "one announcement, as a second would cut off the first")
    }

    @Test func linesNoOneSaidAreNotTakenForSpeechesEchoes() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        game.announcer = nil
        await game.linesRead()
        game.announcer = { said.append($0) }
        #expect(engine.speakForScripts("A rat arrives."))
        #expect(said == ["A rat arrives."])
    }

    @Test func theOtherLinesWaitingAreStillRead() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        game.line("A cat leaves.", runs: [], isPrompt: false, time: 0, lineId: 0)
        #expect(engine.speakForScripts("A rat arrives."))
        await game.linesRead()
        #expect(said == ["A rat arrives.", "A cat leaves."])
    }

    @Test func speechOfALineJustReadIsDropped() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        await game.linesRead()
        #expect(engine.speakForScripts("A rat arrives."))
        #expect(said == ["A rat arrives."])
    }

    @Test func aLineAfterTheSpeechOfItIsNotRead() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        #expect(engine.speakForScripts("A rat arrives."))
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 0)
        await game.linesRead()
        #expect(said == ["A rat arrives."])
    }
}
