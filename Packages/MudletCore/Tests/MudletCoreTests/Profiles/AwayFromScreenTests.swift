import MudletCore
import Testing

// What the app does as it leaves the screen and comes back: the engine told and saved, time asked of iOS while a game
// is connected and given back, and the player warned once as it runs out
@MainActor @Suite struct AwayFromScreenTests {
    let away = AwayFromScreen()

    @Test func leavingWithAGameConnectedSavesAndAsksForTime() {
        #expect(
            away.phaseChanged(to: .inactive, open: ["Achaea"], connected: ["Achaea"]) == [
                .appState(active: false, minimized: false)
            ])
        #expect(
            away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"]) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"]).isEmpty)
    }

    @Test func leavingWithNothingConnectedAsksForTimeOnlyToSave() {
        #expect(
            away.phaseChanged(to: .background, open: ["Achaea"], connected: []) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
        #expect(away.phaseChanged(to: .active, open: [], connected: []) == [.appState(active: true, minimized: false)])
    }

    // IEngineControl.save only starts the save: the time is kept until the engine says it ended
    @Test func theTimeIsKeptUntilTheSaveEnds() {
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        #expect(away.saveFinished(connected: ["Achaea"]).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
        #expect(away.saveFinished(connected: []).isEmpty)
    }

    // The engine has nothing to save and says nothing of it, so no time would be given back until iOS takes it
    @Test func leavingWithNoGameOpenAsksForNoTime() {
        #expect(
            away.phaseChanged(to: .background, open: [], connected: []) == [.appState(active: false, minimized: true)])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        #expect(away.phaseChanged(to: .active, open: [], connected: []) == [.appState(active: true, minimized: false)])
    }

    @Test func aSaveEndingOnScreenGivesNothingBack() {
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: [])
        _ = away.phaseChanged(to: .active, open: [], connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
    }

    @Test func asTheTimeRunsOutTheGamesAreSavedAndThePlayerWarnedOnce() {
        _ = away.phaseChanged(to: .background, open: ["Achaea", "Aardwolf"], connected: ["Achaea", "Aardwolf"])
        #expect(
            away.timeRunningOut(connected: ["Achaea", "Aardwolf"]) == [
                .save, .warnOfSuspension(games: ["Achaea", "Aardwolf"]), .giveBackTime,
            ])
        // Asked again on a later leaving, the player is not told twice while away
        _ = away.phaseChanged(to: .inactive, open: ["Achaea"], connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"])
        #expect(away.timeRunningOut(connected: ["Achaea"]) == [.save, .giveBackTime])
        _ = away.phaseChanged(to: .active, open: ["Achaea"], connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"])
        #expect(
            away.timeRunningOut(connected: ["Achaea"]) == [.save, .warnOfSuspension(games: ["Achaea"]), .giveBackTime])
    }

    @Test func noWarningOnceNothingIsConnected() {
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"])
        #expect(away.timeRunningOut(connected: []) == [.save, .giveBackTime])
        #expect(away.timeRunningOut(connected: []) == [.save])
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
    }

    @Test func theTimeFollowsTheGamesConnectedWhileAway() {
        _ = away.phaseChanged(to: .background, open: ["Achaea"], connected: ["Achaea"])
        #expect(away.saveFinished(connected: ["Achaea"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        // Reconnected on its own while away
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
        #expect(away.connectionsChanged(connected: ["Achaea", "Aardwolf"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
        #expect(away.phaseChanged(to: .active, open: [], connected: []) == [.appState(active: true, minimized: false)])
    }

    @Test func aRefusedTimeWarnsOnceAndIsAskedForAgainAsTheGamesChange() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.timeRefused(connected: ["Achaea"]) == [.save, .warnOfSuspension(games: ["Achaea"])])
        #expect(away.connectionsChanged(connected: ["Achaea", "Aardwolf"]) == [.askForTime])
        #expect(away.timeRefused(connected: ["Achaea", "Aardwolf"]) == [.save])
        #expect(away.phaseChanged(to: .active, connected: ["Achaea"]) == [.appState(active: true, minimized: false)])
    }
}
