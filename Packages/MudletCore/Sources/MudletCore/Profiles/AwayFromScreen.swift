/// What the app does as it leaves the screen and comes back, where Android keeps a foreground service. iOS gives an app
/// that leaves a short while to finish (`UIApplication.beginBackgroundTask`, about 30 seconds) and then suspends it:
/// nothing of the engine runs, no line reaches a trigger, and iOS may take back the games' sockets, so a game stays
/// connected only while it has that time, and sometimes a little after. See `docs/divergences.md`.
@MainActor
public final class AwayFromScreen {
    /// What the app is to do, in order
    public enum Step: Sendable, Hashable {
        /// `IEngineControl.setAppState`, which raises Mudlet's `sysApplicationFocusChangeEvent` in each game, and
        /// saves as the app leaves the front, answered as `save` is
        case appState(active: Bool, minimized: Bool)
        /// `IEngineControl.save`: iOS may end a suspended app without a word. It only starts the save; the app is to
        /// pass each of the engine's statuses `save` to `saveFinished`.
        case save
        /// Ask iOS for time to keep running, for the games connected now
        case askForTime
        /// Give back the time asked for
        case giveBackTime
        /// Tell the player these games may lose their connection now that the app stops running
        case warnOfSuspension(games: [String])
    }

    /// iOS's scene phases, which SwiftUI's `scenePhase` gives
    public enum Phase: Sendable, Hashable {
        case active, inactive, background
    }

    private var phase = Phase.active
    private var hasTime = false
    private var warned = false
    /// The engine's saves asked for, by `save` or by leaving the front, not yet answered. The engine answers each with
    /// one status `save`, in the order asked, so at zero the last save asked for has ended. It counts on these steps
    /// being the only ones to save or set the app's state. It outlives a return to the front: as the answers come in
    /// order, a later leaving's save is answered only after these, and one never answered, behind a load that never
    /// ends or a profile stuck stopping (`IEngineControl.save`), holds back every answer after it, so the time is then
    /// kept until it runs out. The app logs it as the time runs out.
    public private(set) var savesOwed = 0
    private var engineRunning = true

    /// Assumes a running engine and the app in front, as both start
    public init() {}

    /// The scene moved to `phase`, with `connected` the games connected now. Inactive is the app switcher or a call
    /// over it: still on screen, so the games count as seen there, as desktop Mudlet's window behind another.
    public func phaseChanged(to new: Phase, connected: [String]) -> [Step] {
        guard new != phase else { return [] }
        // IEngineControl.setAppState saves as the app leaves the front
        if phase == .active { asked() }
        phase = new
        switch new {
        case .active:
            warned = false
            return [.appState(active: true, minimized: false)] + giveBack()
        case .inactive:
            return [.appState(active: false, minimized: false)]
        case .background:
            if !engineRunning && connected.isEmpty {
                return [.appState(active: false, minimized: true), .save] + giveBack()
            }
            asked()
            // The time covers the save too, which iOS could otherwise cut off a few seconds in
            return [.appState(active: false, minimized: true)] + askForTime() + [.save]
        }
    }

    /// iOS is about to take the time back, with `connected` the games still connected: saved again, as a script may
    /// have changed something since, and the player told once a leaving. The time is given back now; time a game asks
    /// for later while away is kept until this save is answered too.
    public func timeRunningOut(connected: [String]) -> [Step] {
        runningOut(connected: connected, save: true)
    }

    private func runningOut(connected: [String], save: Bool) -> [Step] {
        guard phase == .background else { return giveBack() }
        var steps: [Step] = []
        if save {
            asked()
            steps.append(.save)
        }
        if !connected.isEmpty && !warned {
            warned = true
            steps.append(.warnOfSuspension(games: connected))
        }
        return steps + giveBack()
    }

    /// The games connected changed while away: one connecting, by "Reconnect automatically" or a script, asks for
    /// time again; none left gives it back, once the saves asked for have ended.
    public func connectionsChanged(connected: [String]) -> [Step] {
        guard phase == .background else { return [] }
        if connected.isEmpty { return giveBackIfIdle(connected: []) }
        return askForTime()
    }

    /// iOS refused the time `askForTime` asked for, as when the app has used up its background time, with `connected`
    /// the games connected now: iOS suspends the app soon, so it is taken as the time running out, and asked for again
    /// as the games connected change while away. With `saveFollows`, a save among the steps not yet taken follows the
    /// ask, as leaving's does: that one is the save, and no second is asked for or waited for.
    public func timeRefused(connected: [String], saveFollows: Bool = false) -> [Step] {
        hasTime = false
        return runningOut(connected: connected, save: !saveFollows)
    }

    /// Whether `rest`, the steps after an `.askForTime` iOS refused, save: a `.save`, as leaving's, or an `.appState`
    /// away from the front, which follows the ask only for an engine started away, and saves as a new engine starts as
    /// if in front (`engineStarted`). For `timeRefused`'s `saveFollows`.
    public static func saveFollows(_ rest: some Sequence<Step>) -> Bool {
        rest.contains {
            switch $0 {
            case .save, .appState(active: false, _): true
            default: false
            }
        }
    }

    /// The engine's status `save` said a save ended, saved or not, with `connected` the games connected now: once it
    /// answers the last save asked for, the time kept for it is given back unless a game needs it.
    public func saveFinished(connected: [String]) -> [Step] {
        savesOwed = max(savesOwed - 1, 0)
        return giveBackIfIdle(connected: connected)
    }

    /// The engine stopped, or there is none: it answers no save asked for, so the time kept for them is given back
    /// unless a game needs it, and none is waited for until `engineStarted`.
    public func engineStopped(connected: [String]) -> [Step] {
        engineRunning = false
        savesOwed = 0
        return giveBackIfIdle(connected: connected)
    }

    /// An engine started after `engineStopped`. A new engine starts as if in front: started away, it is told the app's
    /// state, which saves, as leaving the front does.
    public func engineStarted() -> [Step] {
        guard !engineRunning else { return [] }
        engineRunning = true
        switch phase {
        case .active:
            return []
        case .inactive:
            asked()
            return [.appState(active: false, minimized: false)]
        case .background:
            asked()
            // Before setAppState, as it saves
            return askForTime() + [.appState(active: false, minimized: true)]
        }
    }

    private func asked() {
        if engineRunning { savesOwed += 1 }
    }

    private func askForTime() -> [Step] {
        guard !hasTime else { return [] }
        hasTime = true
        return [.askForTime]
    }

    /// Away with no game connected and no save waited for
    private func giveBackIfIdle(connected: [String]) -> [Step] {
        guard phase == .background, connected.isEmpty, savesOwed == 0 else { return [] }
        return giveBack()
    }

    private func giveBack() -> [Step] {
        guard hasTime else { return [] }
        hasTime = false
        return [.giveBackTime]
    }
}
