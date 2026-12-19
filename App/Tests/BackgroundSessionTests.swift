import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor
private final class FakeBackgroundTime: BackgroundTime {
    var events: [String] = []
    var expiring: (@MainActor () -> Void)?
    /// iOS refuses the time, as when the app has used up its background time
    var refuses = false
    /// Read at each begin and end, to see where the engine's saves fall between them
    var saves: () -> Int = { 0 }
    var savesSeen: [Int] = []
    private var next = 1

    func begin(expiring: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier {
        if refuses {
            events.append("refused")
            return .invalid
        }
        events.append("begin \(next)")
        savesSeen.append(saves())
        self.expiring = expiring
        defer { next += 1 }
        return UIBackgroundTaskIdentifier(rawValue: next)
    }

    func end(_ task: UIBackgroundTaskIdentifier) {
        events.append("end \(task.rawValue)")
        savesSeen.append(saves())
    }
}

/// The AppEngines a test makes, held until the test ends: the fake engine holds its host weakly and a session only the
/// control, so an engine the test does not use again would be freed, and the fake's answers to the saves lost. Their
/// defaults are the test's own, forgotten as it ends: an engine that comes to run records in them that this install
/// has run
@MainActor
private final class KeptEngines {
    var engines: [AppEngine] = []
    let suite = "BackgroundSessionTests-\(UUID().uuidString)"

    deinit {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }
}

@MainActor
struct BackgroundSessionTests {
    private let time = FakeBackgroundTime()
    private let session: BackgroundSession
    private let kept = KeptEngines()

    init() {
        session = BackgroundSession(time: time)
    }

    /// An AppEngine over the fake engine, as the app's over its engine, kept until the test ends
    private func appEngine(
        startEngine: (@MainActor (any IEngineHost) -> Bool)? = nil, running: Bool = true
    ) throws -> (control: FakeEngineControl, engine: AppEngine) {
        let defaults = try #require(UserDefaults(suiteName: kept.suite))
        let control = FakeEngineControl(host: nil)
        control.running = running
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), defaults: defaults, startEngine: startEngine)
        control.host = engine
        kept.engines.append(engine)
        return (control, engine)
    }

    /// A session following an AppEngine over the fake engine, as MudletApp's follows the app's
    private func following(
        startEngine: (@MainActor (any IEngineHost) -> Bool)? = nil, running: Bool = true
    ) throws -> (session: BackgroundSession, control: FakeEngineControl, engine: AppEngine) {
        let (control, engine) = try appEngine(startEngine: startEngine, running: running)
        let session = BackgroundSession(engine: control, time: time)
        session.follow(engine)
        return (session, control, engine)
    }

    @Test func leavingWithAGameConnectedKeepsOneTaskUntilTheAppIsBack() {
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .inactive)
        session.phaseChanged(to: .background)
        #expect(time.events == ["begin 1"])

        session.phaseChanged(to: .inactive)
        session.phaseChanged(to: .active)
        session.phaseChanged(to: .active)
        #expect(time.events == ["begin 1", "end 1"])
    }

    @Test func theTimeRunningOutWarnsOnceAndEndsTheTask() {
        var warnings: [[String]] = []
        session.warn = { warnings.append($0) }
        session.connectionsChanged(["Achaea", "Aardwolf"])
        session.phaseChanged(to: .background)

        time.expiring?()
        time.expiring?()
        session.phaseChanged(to: .active)

        #expect(warnings == [["Achaea", "Aardwolf"]])
        #expect(time.events == ["begin 1", "end 1"])
    }

    @Test func leavingWithNothingConnectedHoldsTheTimeUntilTheEngineAnswersTheSaves() async throws {
        let (session, control, _) = try following()
        session.phaseChanged(to: .background)
        #expect(time.events == ["begin 1"])
        await control.savesAnswered()
        #expect(time.events == ["begin 1", "end 1"])

        session.phaseChanged(to: .active)
        #expect(time.events == ["begin 1", "end 1"])
    }

    @Test func aGameDisconnectingBeforeTheAnswerLeavesTheTimeToTheSave() async throws {
        let (session, control, _) = try following()
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        session.connectionsChanged([])
        #expect(time.events == ["begin 1"])
        await control.savesAnswered()
        #expect(time.events == ["begin 1", "end 1"])
    }

    @Test func aGameConnectedKeepsTheTimePastTheAnswer() async throws {
        let (session, control, _) = try following()
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        await control.savesAnswered()
        #expect(time.events == ["begin 1"])
        session.connectionsChanged([])
        #expect(time.events == ["begin 1", "end 1"])
    }

    // LiveEngineControl drops the saves asked of an engine not yet running: no answer would come to give the time back
    @Test func anEngineNotRunningIsWaitedForByNoSave() async throws {
        let (session, control, engine) = try following(startEngine: { _ in false }, running: false)
        engine.start()
        session.phaseChanged(to: .background)
        await control.savesAnswered()
        #expect(time.events.isEmpty)
    }

    // MudletApp follows its engine before starting it, so the start is what tells the session that it runs
    @Test func anEngineStartedOnceFollowedIsWaitedFor() async throws {
        let (session, control, engine) = try following(startEngine: { _ in true })
        engine.start()
        session.phaseChanged(to: .background)
        #expect(time.events == ["begin 1"])
        await control.savesAnswered()
        #expect(time.events == ["begin 1", "end 1"])
    }

    // A session given no engine asks no save of the one it follows, so none is waited for as it runs
    @Test func withNoEngineGivenAnEngineFollowedIsWaitedForByNoSave() throws {
        let (_, engine) = try appEngine()
        session.follow(engine)
        session.phaseChanged(to: .background)
        #expect(time.events.isEmpty)
    }

    // An engine that starts while the app is away is told so, which saves under the time
    @Test func anEngineStartingAwayIsToldSoUnderTheTime() async throws {
        let (session, control, engine) = try following(startEngine: { _ in false }, running: false)
        session.phaseChanged(to: .background)
        engine.start()
        #expect(control.appState == (active: true, minimized: false))
        #expect(time.events.isEmpty)

        control.running = true
        engine.profilesChanged()
        #expect(time.events == ["begin 1"])
        #expect(control.appState == (active: false, minimized: true))
        #expect(control.saves == 1)
        await control.savesAnswered()
        #expect(time.events == ["begin 1", "end 1"])
    }

    // Told the app's state after the ask, which saves: a refusal then adds no save of its own
    @Test func anEngineStartingAwayWithTheTimeRefusedSavesOnce() throws {
        let (session, control, engine) = try following(startEngine: { _ in false }, running: false)
        session.phaseChanged(to: .background)
        engine.start()
        control.running = true
        time.refuses = true
        engine.profilesChanged()
        #expect(time.events == ["refused"])
        #expect(control.saves == 1)
    }

    // Its answers reach the session only through an AppEngine followed, so none is waited for until then
    @Test func anEngineNotFollowedIsWaitedForByNoSave() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        session.phaseChanged(to: .background)
        #expect(control.saves > 0)
        #expect(time.events.isEmpty)
    }

    // The leaving's own save follows a refusal as it leaves: no second is asked for, nor waited for on a later leaving
    @Test func aRefusalOnLeavingLeavesNoSaveOwedToTheNextLeaving() async throws {
        let (session, control, _) = try following()
        session.connectionsChanged(["Achaea"])
        time.refuses = true
        session.phaseChanged(to: .background)
        await control.savesAnswered()
        time.refuses = false
        session.phaseChanged(to: .active)
        session.connectionsChanged([])
        session.phaseChanged(to: .background)
        #expect(time.events == ["refused", "begin 1"])
        await control.savesAnswered()
        #expect(time.events == ["refused", "begin 1", "end 1"])
    }

    @Test func withNoEngineAndNoGameNoTimeIsAskedFor() {
        session.phaseChanged(to: .background)
        #expect(time.events.isEmpty)
    }

    @Test func timeRefusedIsAskedForAgainAsAnotherGameConnects() {
        time.refuses = true
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        time.refuses = false
        session.connectionsChanged(["Achaea", "Aardwolf"])
        #expect(time.events == ["refused", "begin 1"])
    }

    @Test func leavingTellsTheEngineAndSaves() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        let saves = control.saves
        session.phaseChanged(to: .background)
        #expect(control.appState == (active: false, minimized: true))
        #expect(control.saves > saves)
    }

    @Test func timeRefusedWarnsAtOnce() {
        var warnings: [[String]] = []
        session.warn = { warnings.append($0) }
        time.refuses = true
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        #expect(warnings == [["Achaea"]])
    }

    @Test func leavingSavesWithinTheTimeAskedFor() async throws {
        let (session, control, _) = try following()
        let before = control.saves
        time.saves = { control.saves }
        session.phaseChanged(to: .background)
        await control.savesAnswered()
        #expect(time.events == ["begin 1", "end 1"])
        // Leaving the front saves once before the time is asked for, as the engine does
        #expect(time.savesSeen == [before + 1, before + 2])
    }

    // What marks the files no backup takes runs as each save ends, which may have replaced a marked file
    @Test func eachSaveIsFollowedBySaved() async throws {
        let (session, control, _) = try following()
        let before = control.saves
        var savesSeen: [Int] = []
        session.saved = { savesSeen.append(control.saves) }
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        #expect(savesSeen.isEmpty)
        await control.savesAnswered()
        time.expiring?()
        await control.savesAnswered()
        // Leaving the front's save and the phase's, each answered after both were asked
        #expect(savesSeen == [before + 2, before + 2, before + 3])
    }

    // The alerts are the app's, so they follow the phase of every window together, which is what this is given
    @Test func theAlertsFollowTheAppsPhase() {
        let games = OpenGames(appActive: true)
        let alerts = GameAlerts(games: games, poster: AppEngineTests.PostedNotifications(), withText: { false })
        session.alerts = alerts
        session.phaseChanged(to: .inactive)
        #expect(games.appActive)
        session.phaseChanged(to: .background)
        #expect(!games.appActive)
        session.phaseChanged(to: .active)
        #expect(games.appActive)
    }

    // From the app switcher, as iOS leaves: leaving the front saved there, and a refusal adds none to the background's
    @Test func goingToTheBackgroundWithTheTimeRefusedSavesOnce() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        session.phaseChanged(to: .inactive)
        let before = control.saves
        time.refuses = true
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        #expect(control.saves == before + 1)
    }

    // Under the app switcher the game shows, so the alerts count it seen, but a tell still sounds
    @Test func tellsAreSilentOnlyWhileTheAppIsActive() {
        let notifications = GameNotifications()
        session.notifications = notifications
        session.phaseChanged(to: .inactive)
        #expect(!notifications.appActive)
        session.phaseChanged(to: .background)
        #expect(!notifications.appActive)
        session.phaseChanged(to: .active)
        #expect(notifications.appActive)
    }

    @Test func aRefusalWhileAwaySavesAndWarns() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        var warnings: [[String]] = []
        session.warn = { warnings.append($0) }
        session.phaseChanged(to: .background)
        let before = control.saves
        time.refuses = true
        session.connectionsChanged(["Achaea"])
        #expect(control.saves == before + 1)
        #expect(warnings == [["Achaea"]])
    }
}
