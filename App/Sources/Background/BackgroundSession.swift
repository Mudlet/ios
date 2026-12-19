import MudletCore
import OSLog
import SwiftUI
import UIKit

/// Takes `AwayFromScreen`'s steps as the app leaves the screen and comes back: the engine told and saved, background
/// time asked for as it leaves, kept while a game is connected or until the engine answers the saves, and given back,
/// and `warn` given the games that may lose their connection as the time runs out or is refused.
@MainActor
final class BackgroundSession {
    /// Nil where no engine is given, as in tests: its steps are then skipped. No save is waited for from it until an
    /// `AppEngine` followed says it runs (`follow`), as only the AppEngine passes on its answers.
    let engine: (any IEngineControl)?
    /// Given the games that may lose their connection, to tell the player
    var warn: ([String]) -> Void = { _ in }
    /// Told the app's phase, not a window's: an iPad window going to the background leaves the app in front
    var alerts: GameAlerts?
    var notifications: GameNotifications?
    /// Runs as each save of the engine's ends (`saveAnswered`), which may have replaced files that were marked as no
    /// backup's
    var saved: () -> Void = {}

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Background")

    private let away = AwayFromScreen()
    private let time: any BackgroundTime
    private var connected: [String] = []
    private var task: UIBackgroundTaskIdentifier?

    init(engine: (any IEngineControl)? = nil, time: any BackgroundTime = SystemBackgroundTime()) {
        self.engine = engine
        self.time = time
        // Until a followed AppEngine says it runs: a save no answer reaches would keep the time until it ran out
        perform(away.engineStopped(connected: connected))
    }

    /// Follows `engine` from now on: the games it has online, its answers to the saves, and whether it runs
    func follow(_ engine: AppEngine) {
        engine.onGamesOnline = { [weak self] in self?.connectionsChanged($0) }
        engine.onSaveAnswered = { [weak self] in self?.saveAnswered() }
        engine.onRunning = { [weak self] in self?.engineRunning($0) }
    }

    /// The engine's status `save`, saved or not, which answers each save and each leaving of the front in turn
    /// (`IEngineControl.save`): the time is kept until the last one asked for is answered
    func saveAnswered() {
        saved()
        perform(away.saveFinished(connected: connected))
    }

    /// Whether the engine runs. One that does not, before `AppEngine.start()` or while it waits for another to stop,
    /// drops what it is told (`LiveEngineControl`) and so answers no save: none is waited for then, and the time is the
    /// games' alone. Ignored with no `engine`: nothing is asked of it, so no answer is waited for whether it runs.
    func engineRunning(_ running: Bool) {
        guard engine != nil else { return }
        perform(running ? away.engineStarted() : away.engineStopped(connected: connected))
    }

    /// The app's scene phase, which is every window's together, so iPad's second window does not count as leaving
    func phaseChanged(to phase: ScenePhase) {
        // Inactive, as under the app switcher, still shows the game, so its lines count as seen
        alerts?.appState(active: phase != .background)
        // A tell is silent only while the app is active, as Android's is in front
        notifications?.appActive = phase == .active
        if phase == .background { notifications?.leftForTheBackground() }
        let new: AwayFromScreen.Phase
        switch phase {
        case .active: new = .active
        case .inactive: new = .inactive
        case .background: new = .background
        @unknown default: return
        }
        perform(away.phaseChanged(to: new, connected: connected))
    }

    /// The names of the games connected now
    func connectionsChanged(_ games: [String]) {
        connected = games
        perform(away.connectionsChanged(connected: games))
    }

    private func timeRunningOut() {
        guard task != nil else { return }
        // The saves still owed kept the time until now: slow ones, or ones never answered (IEngineControl.save)
        let (games, owed) = (connected.count, away.savesOwed)
        Self.log.notice("Background time ran out with \(games) games connected and \(owed) saves unanswered")
        perform(away.timeRunningOut(connected: connected))
        // iOS ends an app that keeps its time past this handler
        giveBackTime()
    }

    private func perform(_ steps: [AwayFromScreen.Step]) {
        for (index, step) in steps.enumerated() {
            switch step {
            case .appState(let active, let minimized):
                engine?.setAppState(active: active, minimized: minimized)
            case .save:
                engine?.save()
            case .askForTime:
                guard task == nil else { continue }
                let begun = time.begin { [weak self] in self?.timeRunningOut() }
                if begun == .invalid {
                    Self.log.notice("Background time refused with \(self.connected.count) games connected")
                    // Leaving, or an engine starting away, saves after asking: a second save would only repeat it
                    let saveFollows = AwayFromScreen.saveFollows(steps[(index + 1)...])
                    perform(away.timeRefused(connected: connected, saveFollows: saveFollows))
                } else {
                    Self.log.notice("Background time begun with \(self.connected.count) games connected")
                    task = begun
                }
            case .giveBackTime:
                giveBackTime()
            case .warnOfSuspension(let games):
                warn(games)
            }
        }
    }

    private func giveBackTime() {
        guard let task else { return }
        self.task = nil
        time.end(task)
        Self.log.notice("Background time given back")
    }
}
