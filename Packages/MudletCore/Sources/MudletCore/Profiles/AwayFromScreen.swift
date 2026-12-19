/// What the app does as it leaves the screen and comes back, where Android keeps a foreground service. iOS gives an app
/// that leaves a short while to finish (`UIApplication.beginBackgroundTask`, about 30 seconds) and then suspends it:
/// nothing of the engine runs, no line reaches a trigger, and iOS may take back the games' sockets, so a game stays
/// connected only while it has that time, and sometimes a little after. See `docs/divergences.md`.
@MainActor
public final class AwayFromScreen {
    /// What the app is to do, in order
    public enum Step: Sendable, Hashable {
        /// `IEngineControl.setAppState`, which raises Mudlet's `sysApplicationFocusChangeEvent` in each game, and
        /// saves as the app leaves the front
        case appState(active: Bool, minimized: Bool)
        /// `IEngineControl.save`: iOS may end a suspended app without a word. It only starts the save; the app passes
        /// each of the engine's statuses `save` to `saveFinished`.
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
    /// being the only ones to save or set the app's state.
    private var unanswered = 0
    private var engineRunning = true

    /// With an engine running, as it started, in front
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
            var steps: [Step] = [.appState(active: false, minimized: true)]
            asked()
            // The time covers the save too, which iOS could otherwise cut off a few seconds in
            guard unanswered > 0 || !connected.isEmpty else { return steps + [.save] + giveBack() }
            if !hasTime {
                hasTime = true
                steps.append(.askForTime)
            }
            return steps + [.save]
        }
    }

    /// iOS is about to take the time back, with `connected` the games still connected: saved again, as a script may
    /// have changed something since, and the player told once a leaving.
    public func timeRunningOut(connected: [String]) -> [Step] {
        guard phase == .background else { return giveBack() }
        var steps: [Step] = [.save]
        asked()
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
        if connected.isEmpty { return unanswered > 0 ? [] : giveBack() }
        guard !hasTime else { return [] }
        hasTime = true
        return [.askForTime]
    }

    /// iOS refused the time `askForTime` asked for, as when the app has used up its background time, with `connected`
    /// the games connected now: iOS suspends the app soon, so it is taken as the time running out, and asked for again
    /// as the games connected change while away.
    public func timeRefused(connected: [String]) -> [Step] {
        hasTime = false
        return timeRunningOut(connected: connected)
    }

    /// The engine's status `save` said a save ended, saved or not, with `connected` the games connected now: once it
    /// answers the last save asked for, the time kept for it is given back unless a game needs it.
    public func saveFinished(connected: [String]) -> [Step] {
        unanswered = max(unanswered - 1, 0)
        guard phase == .background, unanswered == 0, connected.isEmpty else { return [] }
        return giveBack()
    }

    /// The engine stopped, or there is none: it answers no save asked for, so the time kept for them is given back
    /// unless a game needs it, and none is waited for until `engineStarted`.
    public func engineStopped(connected: [String]) -> [Step] {
        engineRunning = false
        unanswered = 0
        guard phase == .background, connected.isEmpty else { return [] }
        return giveBack()
    }

    /// An engine started, which starts in front: away, it is told so, as it was told on leaving.
    public func engineStarted() -> [Step] {
        engineRunning = true
        guard phase != .active else { return [] }
        asked()
        return [.appState(active: false, minimized: phase == .background)]
    }

    private func asked() {
        if engineRunning { unanswered += 1 }
    }

    private func giveBack() -> [Step] {
        guard hasTime else { return [] }
        hasTime = false
        return [.giveBackTime]
    }
}
