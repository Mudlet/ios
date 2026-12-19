import MudletCore
import Testing

@MainActor struct AppRunsTests {
    private let store = MemorySettingsStore()

    private func nextRun(bootedAt: Double = 1_000_000) -> AppRuns { AppRuns(store: store, bootedAt: bootedAt) }

    @Test func theFirstRunFollowsNoEnding() {
        let runs = nextRun()
        #expect(runs.started() == .clean)
        #expect(runs.notice(after: .clean) == nil)
    }

    @Test func aRunThatRecordedItsEndEndedCleanly() {
        let runs = nextRun()
        _ = runs.started()
        runs.moved(front: false, connected: 2)
        runs.ending()
        #expect(nextRun().started() == .clean)
    }

    @Test func aRunLastInFrontCrashed() {
        let runs = nextRun()
        _ = runs.started()
        runs.moved(front: false, connected: 1)
        runs.moved(front: true)
        let next = nextRun()
        #expect(next.started() == .crashed)
        #expect(next.notice(after: .crashed) == .crashed)
    }

    @Test func aRunLastAwayWasEndedThere() {
        let runs = nextRun()
        _ = runs.started()
        runs.moved(front: false, connected: 1)
        #expect(nextRun().started() == .endedAway(connected: true))

        let idle = nextRun()
        idle.moved(front: false)
        #expect(nextRun().started() == .endedAway(connected: false))
    }

    @Test func eachEndingIsReadOnce() {
        let runs = nextRun()
        _ = runs.started()
        #expect(nextRun().started() == .crashed)
        // The run that read it recorded itself in front, so a third read finds it crashed in turn, not the first
        let third = nextRun()
        third.ending()
        #expect(nextRun().started() == .clean)
    }

    @Test func endingAwayIsExplainedOnlyWithGamesConnectedAndUntilAnswered() {
        let runs = nextRun()
        #expect(runs.notice(after: .endedAway(connected: false)) == nil)
        #expect(runs.notice(after: .endedAway(connected: true)) == .endedAway)
        runs.stoppedAnswered = true
        #expect(nextRun().notice(after: .endedAway(connected: true)) == nil)
        #expect(nextRun().notice(after: .crashed) == .crashed)
    }

    @Test func theStoredNamesAreAndroidsWhereAndroidHasThem() {
        let runs = nextRun()
        runs.stoppedAnswered = true
        #expect(store.values["engineStoppedAnswered"] as? Bool == true)
        runs.moved(front: false, connected: 1)
        #expect(store.values["appRun"] as? String == "awayConnected")
        runs.moved(front: false)
        #expect(store.values["appRun"] as? String == "away")
        runs.moved(front: true)
        #expect(store.values["appRun"] as? String == "front")
        runs.ending()
        #expect(store.values["appRun"] as? String == "ended")
    }

    @Test func aRunFromBeforeTheDeviceStartedEndedWithIt() {
        _ = nextRun().started()
        // The same start read a few seconds apart, then a restart
        #expect(nextRun(bootedAt: 1_000_002).started() == .crashed)
        #expect(nextRun(bootedAt: 1_003_600).started() == .clean)
    }

    @Test func aLaunchArgumentAnswersAsAString() {
        store.set("YES", forKey: "engineStoppedAnswered")
        #expect(nextRun().stoppedAnswered)
        store.set("NO", forKey: "engineStoppedAnswered")
        #expect(!nextRun().stoppedAnswered)
    }
}
