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
                .appState(active: false, minimized: true), .save, .askForTime,
            ])
        #expect(away.phaseChanged(to: .background, connected: ["Achaea"]).isEmpty)
    }

    @Test func leavingWithNothingConnectedAsksForNoTime() {
        #expect(
            away.phaseChanged(to: .background, connected: []) == [.appState(active: false, minimized: true), .save])
        #expect(away.phaseChanged(to: .active, connected: []) == [.appState(active: true, minimized: false)])
    }

    @Test func comingBackGivesTheTimeBack() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.phaseChanged(to: .inactive, connected: ["Achaea"]).isEmpty)
        #expect(
            away.phaseChanged(to: .active, connected: ["Achaea"]) == [
                .appState(active: true, minimized: false), .giveBackTime,
            ])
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
    }

    @Test func theTimeIsGivenBackOnceTheLastGameIsGone() {
        _ = away.phaseChanged(to: .background, connected: ["Achaea"])
        #expect(away.nothingConnected() == [.giveBackTime])
        #expect(away.nothingConnected().isEmpty)
        #expect(away.phaseChanged(to: .active, connected: []) == [.appState(active: true, minimized: false)])
    }
}
