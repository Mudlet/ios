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
        let engine = AppEngine(
            passwords: passwords, control: control, settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        control.settings = [AppSetting.readNewText.key: .bool(true)]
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

    // The settings, and a game whose screen does not show

    @Test func newTextIsNotReadWhileItsGameHasThatOff() async throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        try game.settings.change(AppSetting.readNewText, to: false)
        game.line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 9001)
        await game.linesRead()
        #expect(said.isEmpty)
        #expect(engine.speakForScripts("You feel hungry."), "scripts still speak")
        #expect(said == ["You feel hungry."])
        // Turned off as a line waits to be read, too
        try game.settings.change(AppSetting.readNewText, to: true)
        game.line("A cat arrives.", runs: [], isPrompt: false, time: 0, lineId: 9002)
        try game.settings.change(AppSetting.readNewText, to: false)
        await game.linesRead()
        #expect(said == ["You feel hungry."])
    }

    @Test func scriptsSpeakInTheEnginesVoiceWithVoiceOversOff() throws {
        let (engine, game) = try connectedGame()
        var said: [String] = []
        game.announcer = { said.append($0) }
        engine.settings.set(AppSetting.scriptSpeechThroughScreenReader, false)
        #expect(!engine.speakForScripts("You feel hungry."))
        #expect(said.isEmpty)
    }

    // As with the start screen up over it on an iPhone
    @Test func theGameInFrontIsReadWithNoScreenOfItsShowing() async throws {
        let (engine, games) = try connectedGames(["First", "Second"])
        var said: [String] = []
        let speech = FrontGameSpeech { said.append($0) }
        for game in games { game.frontSpeech = { speech } }
        games[0].line("Not heard.", runs: [], isPrompt: false, time: 0, lineId: 9001)
        games[1].line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 9002)
        await games[0].linesRead()
        await games[1].linesRead()
        #expect(said == ["A rat arrives."])
        #expect(engine.speakForScripts("You feel hungry."))
        #expect(said.last == "You feel hungry.")
    }

    @Test func theFrontGamesLinesWaitForTheLastOfThemToBeSaid() async throws {
        let (engine, game) = try connectedGame()
        // The game does not keep it, and is in front only while it lives
        defer { withExtendedLifetime(engine) {} }
        var said: [String] = []
        let speech = FrontGameSpeech { said.append($0) }
        var now = 100.0
        speech.now = { now }
        game.frontSpeech = { speech }
        game.line("One.", runs: [], isPrompt: false, time: 0, lineId: 9001)
        await game.linesRead()
        #expect(said == ["One."])
        game.line("Two.", runs: [], isPrompt: false, time: 0, lineId: 9002)
        game.line("Three.", runs: [], isPrompt: false, time: 0, lineId: 9003)
        try await Task.sleep(for: .milliseconds(600))
        #expect(said == ["One."])
        speech.ended("A row's label")
        #expect(speech.busy)
        speech.ended("One.")
        await game.linesRead()
        #expect(said == ["One.", "Two.\nThree."])
        // A script's speech does not wait, nor is it waited for; and a clear leaves what does waiting
        #expect(game.scriptSpeech("Low health."))
        #expect(said.last == "Low health.")
        game.line("Four.", runs: [], isPrompt: false, time: 0, lineId: 9004)
        game.cleared()
        #expect(said.last == "Low health.")
        speech.ended("Two.\nThree.")
        await game.linesRead()
        #expect(said.last == "Four.")
        // One whose end is never told holds the rest up only so long
        now += FrontGameSpeech.longest
        #expect(!speech.busy)
    }

    // An iPad's window shows another game than the one in front, whose own screen does not
    @Test(arguments: [0, 1]) func speechIsSaidForTheLineOfItsWords(speaker: Int) async throws {
        let (engine, games) = try connectedGames(["First", "Second"])
        var said: [String] = []
        games[0].announcer = { said.append("First: " + $0) }
        let speech = FrontGameSpeech { said.append("Second: " + $0) }
        games[1].frontSpeech = { speech }
        games[speaker].line("A rat arrives.", runs: [], isPrompt: false, time: 0, lineId: 9001)
        #expect(engine.speakForScripts("A rat arrives."))
        await games[speaker].linesRead()
        #expect(said == [games[speaker].name + ": A rat arrives."])
        // Just read, or just spoken: not again, whichever of them would say it
        games[speaker].line("A cat arrives.", runs: [], isPrompt: false, time: 0, lineId: 9002)
        speech.ended("A rat arrives.")
        await games[speaker].linesRead()
        #expect(engine.speakForScripts("A cat arrives."))
        #expect(said.count == 2)
    }

    @Test func theAppReadsTheFrontGameWhileVoiceOverRunsAndTheAppIsNotAway() throws {
        let (engine, games) = try connectedGames(["First", "Second"])
        #expect(games[1].announcer == nil)
        engine.voiceOverRuns = { true }
        #expect(games[1].announcer != nil)
        #expect(games[0].announcer == nil)
        engine.alerts.appState(active: false)
        #expect(games[1].announcer == nil)
    }

    // A script's announce(), as Android's ScreenReaderTest's announceIsReadAssertiveOrPolite and ProfileSession's
    // naming of a game in the background
    private struct Said: Equatable {
        let text: String
        let assertive: Bool
    }

    private func announced(by game: GameSession) -> () -> [Said] {
        var said: [Said] = []
        game.scriptAnnouncer = { said.append(Said(text: $0, assertive: $1)) }
        return { said }
    }

    @Test func theFrontGamesAnnouncementIsSaidAsItIs() throws {
        let (engine, games) = try connectedGames(["First", "Second"])
        #expect(engine.openGames.front == "Second")
        let said = announced(by: games[1])
        games[1].announce("Run!", assertive: true)
        games[1].announce("You are hungry.", assertive: false)
        #expect(said() == [Said(text: "Run!", assertive: true), Said(text: "You are hungry.", assertive: false)])
    }

    @Test func anotherGamesAnnouncementNamesItAndDoesNotInterrupt() throws {
        let (_, games) = try connectedGames(["First", "Second"])
        let said = announced(by: games[0])
        games[0].announce("Run!", assertive: true)
        #expect(said() == [Said(text: "First: Run!", assertive: false)])
    }

    @Test func blankTextIsNotAnnounced() throws {
        let (_, game) = try connectedGame()
        let said = announced(by: game)
        game.announce(" ", assertive: true)
        #expect(said().isEmpty)
    }

    @Test func nothingIsAnnouncedInTheBackground() throws {
        let (engine, game) = try connectedGame()
        let said = announced(by: game)
        engine.alerts.appState(active: false)
        game.announce("Run!", assertive: true)
        #expect(said().isEmpty)
        engine.alerts.appState(active: true)
        game.announce("Run!", assertive: true)
        #expect(said() == [Said(text: "Run!", assertive: true)])
    }
}
