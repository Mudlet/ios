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

@MainActor
struct BackgroundSessionTests {
    private let time = FakeBackgroundTime()
    private let session: BackgroundSession

    init() {
        session = BackgroundSession(time: time)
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

    @Test func leavingWithNothingConnectedHoldsTheTimeOnlyAroundTheSave() {
        session.phaseChanged(to: .background)
        #expect(time.events == ["begin 1", "end 1"])

        session.phaseChanged(to: .active)
        #expect(time.events == ["begin 1", "end 1"])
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

    @Test func leavingSavesWithinTheTimeAskedFor() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        let before = control.saves
        time.saves = { control.saves }
        session.phaseChanged(to: .background)
        #expect(time.events == ["begin 1", "end 1"])
        // Leaving the front saves once before the time is asked for, as the engine does
        #expect(time.savesSeen == [before + 1, before + 2])
    }

    // What marks the files no backup takes runs after each save, which may have replaced a marked file
    @Test func eachSaveIsFollowedBySaved() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
        let before = control.saves
        var savesSeen: [Int] = []
        session.saved = { savesSeen.append(control.saves) }
        session.connectionsChanged(["Achaea"])
        session.phaseChanged(to: .background)
        time.expiring?()
        // The first save is leaving the front's, which the phase's own mark follows
        #expect(savesSeen == [before + 2, before + 3])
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

    @Test func leavingWithTheTimeRefusedSavesOnce() {
        let control = FakeEngineControl(host: nil)
        let session = BackgroundSession(engine: control, time: time)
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
