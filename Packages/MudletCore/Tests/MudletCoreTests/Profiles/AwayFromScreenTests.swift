import MudletCore
import Testing

// What the app does as it leaves the screen and comes back: the engine told and saved, time asked of iOS while a game
// is connected and given back, and the player warned once as it runs out
@MainActor @Suite struct AwayFromScreenTests {
    let away = AwayFromScreen()

    @Test func leavingWithAGameConnectedSavesAndAsksForTime() {
        #expect(away.phaseChanged(to: .inactive, connected: ["Achaea"]) == [.appState(active: false, minimized: false)])
        #expect(
            away.phaseChanged(to: .background, connected: ["Achaea"]) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(away.phaseChanged(to: .background, connected: ["Achaea"]).isEmpty)
    }

    @Test func leavingWithNothingConnectedAsksForTimeOnlyToSave() {
        _ = away.phaseChanged(to: .inactive, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(
            away.phaseChanged(to: .background, connected: []) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
        #expect(away.phaseChanged(to: .active, connected: []) == [.appState(active: true, minimized: false)])
    }

    @Test func theTimeIsKeptUntilTheSaveEnds() {
        _ = away.phaseChanged(to: .inactive, connected: ["Achaea"])
        _ = away.saveFinished(connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
        #expect(away.saveFinished(connected: []).isEmpty)
    }

    // The engine answers each save in the order asked, setAppState's on leaving the front too: the time is kept until
    // the answer to the save it was asked for, not an earlier one's
    @Test func theEnginesOwnSaveOnLeavingTheFrontDoesNotEndTheWait() {
        _ = away.phaseChanged(to: .inactive, connected: [])
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    @Test func anEarlierLeavingsSaveDoesNotEndTheWait() {
        // Straight from active: setAppState saves, then the save asked for
        _ = away.phaseChanged(to: .background, connected: [])
        _ = away.phaseChanged(to: .active, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    @Test func theSaveAsTheTimeRunsOutIsWaitedForToo() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        _ = away.saveFinished(connected: ["Achaea"])
        _ = away.saveFinished(connected: ["Achaea"])
        #expect(
            away.timeRunningOut(connected: ["Achaea"]) == [.save, .warnOfSuspension(games: ["Achaea"]), .giveBackTime])
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // Back from the app switcher without coming to the front: the engine left the front once, and saves once more
    @Test func backFromTheAppSwitcherOnlyTheNewSaveIsWaitedFor() {
        _ = away.phaseChanged(to: .inactive, connected: [])
        _ = away.phaseChanged(to: .background, connected: [])
        _ = away.phaseChanged(to: .inactive, connected: [])
        #expect(
            away.phaseChanged(to: .background, connected: []) == [.appState(active: false, minimized: true), .save])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // A stopped engine answers no save: LiveEngineControl drops what it tells after stop(), its "not saved: closing"
    // too, and saves nothing after
    @Test func aStoppedEnginesSavesAreNotWaitedFor() {
        _ = away.phaseChanged(to: .inactive, connected: [])
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.engineStopped(connected: []) == [.giveBackTime])
        _ = away.phaseChanged(to: .active, connected: [])
        _ = away.phaseChanged(to: .inactive, connected: [])
        #expect(
            away.phaseChanged(to: .background, connected: []) == [.appState(active: false, minimized: true), .save])
    }

    @Test func aStoppedEngineLeavesTheTimeToTheGamesConnected() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.engineStopped(connected: ["Achaea"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
    }

    // An engine starts in front, as MudletEngine: started away, it is told so, which saves
    @Test func anEngineStartedAwayIsToldSoAndItsSaveWaitedFor() {
        _ = away.engineStopped(connected: [])
        _ = away.phaseChanged(to: .inactive, connected: [])
        #expect(away.engineStarted() == [.appState(active: false, minimized: false)])
        #expect(
            away.phaseChanged(to: .background, connected: []) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    @Test func anEngineStartedInTheBackgroundSavesUnderTheTime() {
        _ = away.engineStopped(connected: [])
        #expect(
            away.phaseChanged(to: .background, connected: []) == [.appState(active: false, minimized: true), .save])
        #expect(away.engineStarted() == [.askForTime, .appState(active: false, minimized: true)])
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // An answer when none is waited for does not end a later wait early
    @Test func anAnswerNotWaitedForIsDropped() {
        _ = away.phaseChanged(to: .inactive, connected: [])
        _ = away.saveFinished(connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // The engine running was told on leaving, and leaves the front no more: nothing to tell or wait for
    @Test func anEngineRunningIsNotStartedTwice() {
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.engineStarted().isEmpty)
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // With no engine no save is waited for: the time is for the games connected alone
    @Test func withNoEngineTheTimeFollowsTheGamesAlone() {
        _ = away.engineStopped(connected: ["Achaea"])
        #expect(
            away.phaseChanged(to: .background, connected: ["Achaea"]) == [
                .appState(active: false, minimized: true), .askForTime, .save,
            ])
        #expect(
            away.timeRunningOut(connected: ["Achaea"]) == [.save, .warnOfSuspension(games: ["Achaea"]), .giveBackTime])
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
    }

    @Test func anEngineStartedInTheBackgroundUnderAGamesTimeAsksForNoMore() {
        _ = away.engineStopped(connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.engineStarted() == [.appState(active: false, minimized: true)])
        #expect(away.saveFinished(connected: ["Achaea"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
    }

    @Test func anEngineStartedInFrontIsToldNothing() {
        _ = away.engineStopped(connected: [])
        #expect(away.engineStarted().isEmpty)
        _ = away.phaseChanged(to: .inactive, connected: [])
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    @Test func comingBackGivesTheTimeBack() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        // Back on screen behind the app switcher or a call: no longer minimized
        #expect(away.phaseChanged(to: .inactive, connected: ["Achaea"]) == [.appState(active: false, minimized: false)])
        #expect(
            away.phaseChanged(to: .active, connected: ["Achaea"]) == [
                .appState(active: true, minimized: false), .giveBackTime,
            ])
    }

    @Test func aSaveEndingOnScreenGivesNothingBack() {
        _ = away.phaseChanged(to: .background, connected: [])
        _ = away.phaseChanged(to: .active, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
    }

    @Test func asTheTimeRunsOutTheGamesAreSavedAndThePlayerWarnedOnce() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea", "Aardwolf"])
        #expect(
            away.timeRunningOut(connected: ["Achaea", "Aardwolf"]) == [
                .save, .warnOfSuspension(games: ["Achaea", "Aardwolf"]), .giveBackTime,
            ])
        // Asked again on a later leaving, the player is not told twice while away
        _ = away.phaseChanged(to: .inactive, connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.timeRunningOut(connected: ["Achaea"]) == [.save, .giveBackTime])
        _ = away.phaseChanged(to: .active, connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(
            away.timeRunningOut(connected: ["Achaea"]) == [.save, .warnOfSuspension(games: ["Achaea"]), .giveBackTime])
    }

    @Test func noWarningOnceNothingIsConnected() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.timeRunningOut(connected: []) == [.save, .giveBackTime])
        #expect(away.timeRunningOut(connected: []) == [.save])
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
    }

    @Test func theTimeFollowsTheGamesConnectedWhileAway() {
        _ = away.phaseChanged(to: .inactive, connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.saveFinished(connected: ["Achaea"]).isEmpty)
        #expect(away.saveFinished(connected: ["Achaea"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
        #expect(away.connectionsChanged(connected: []).isEmpty)
        // Reconnected on its own while away
        #expect(away.connectionsChanged(connected: ["Achaea"]) == [.askForTime])
        #expect(away.connectionsChanged(connected: ["Achaea", "Aardwolf"]).isEmpty)
        #expect(away.connectionsChanged(connected: []) == [.giveBackTime])
        #expect(away.phaseChanged(to: .active, connected: []) == [.appState(active: true, minimized: false)])
    }

    // Refused as it leaves, before the leaving's own save: that is the save, and none is asked or waited for twice
    @Test func aRefusalOnLeavingAsksForNoSecondSave() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.timeRefused(connected: ["Achaea"], saveFollows: true) == [.warnOfSuspension(games: ["Achaea"])])
        _ = away.saveFinished(connected: ["Achaea"])
        _ = away.saveFinished(connected: ["Achaea"])
        #expect(away.savesOwed == 0)
        _ = away.phaseChanged(to: .active, connected: ["Achaea"])
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
    }

    // An engine started in the background is told the app's state after the ask, which saves as leaving's does
    @Test func aRefusalAsAnEngineStartsInTheBackgroundAsksForNoSecondSave() throws {
        _ = away.engineStopped(connected: [])
        _ = away.phaseChanged(to: .background, connected: [])
        let steps = away.engineStarted()
        let rest = try #require(steps.firstIndex(of: .askForTime)).advanced(by: 1)
        #expect(AwayFromScreen.saveFollows(steps[rest...]))
        #expect(away.timeRefused(connected: [], saveFollows: true).isEmpty)
        #expect(away.savesOwed == 1)
    }

    @Test func onlyASaveOrLeavingTheFrontIsASaveFollowing() {
        #expect(AwayFromScreen.saveFollows([.save]))
        #expect(AwayFromScreen.saveFollows([.appState(active: false, minimized: true)]))
        #expect(AwayFromScreen.saveFollows([.appState(active: false, minimized: false)]))
        #expect(!AwayFromScreen.saveFollows([]))
        #expect(!AwayFromScreen.saveFollows([.appState(active: true, minimized: false), .giveBackTime]))
        #expect(!AwayFromScreen.saveFollows([.warnOfSuspension(games: ["Achaea"])]))
    }

    // The engine answers in order, so a save still owed as the app comes back is answered before the next leaving's
    @Test func aSaveOwedOnComingBackIsAnsweredBeforeTheNextLeavings() {
        _ = away.phaseChanged(to: .background, connected: [])
        _ = away.saveFinished(connected: [])
        _ = away.phaseChanged(to: .active, connected: [])
        #expect(away.savesOwed == 1)
        _ = away.phaseChanged(to: .background, connected: [])
        #expect(away.savesOwed == 3)
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []).isEmpty)
        #expect(away.saveFinished(connected: []) == [.giveBackTime])
        #expect(away.savesOwed == 0)
    }

    @Test func aRefusedTimeWarnsOnceAndIsAskedForAgainAsTheGamesChange() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(
            away.timeRefused(connected: ["Achaea"], saveFollows: false) == [.save, .warnOfSuspension(games: ["Achaea"])])
        #expect(away.connectionsChanged(connected: ["Achaea", "Aardwolf"]) == [.askForTime])
        #expect(away.timeRefused(connected: ["Achaea", "Aardwolf"], saveFollows: false) == [.save])
        #expect(away.phaseChanged(to: .active, connected: ["Achaea"]) == [.appState(active: true, minimized: false)])
    }
}
