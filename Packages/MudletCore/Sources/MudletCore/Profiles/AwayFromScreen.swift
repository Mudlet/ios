/// What the app does as it leaves the screen and comes back, where Android keeps a foreground service. iOS gives an app
/// that leaves a short while to finish (`UIApplication.beginBackgroundTask`, about 30 seconds) and then suspends it:
/// nothing of the engine runs, no line reaches a trigger, and iOS may take back the games' sockets, so a game stays
/// connected only while it has that time, and sometimes a little after. See `docs/divergences.md`.
@MainActor
public final class AwayFromScreen {
    /// What the app is to do, in order
    public enum Step: Sendable, Hashable {
        /// `IEngineControl.setAppState`, which raises Mudlet's `sysApplicationFocusChangeEvent` in each game
        case appState(active: Bool, minimized: Bool)
        /// `IEngineControl.save`: iOS may end a suspended app without a word. It only starts the save; the app calls
        /// `saveFinished` once the engine's status `save` says it ended.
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
    private var saving = false

    public init() {}

    /// The scene moved to `phase`, with `open` the games open now and `connected` those of them connected. Inactive is
    /// the app switcher or a call over it: still on screen, so the games count as seen there, as desktop Mudlet's window
    /// behind another.
    public func phaseChanged(to new: Phase, open: [String], connected: [String]) -> [Step] {
        guard new != phase else { return [] }
        phase = new
        switch new {
        case .active:
            warned = false
            saving = false
            return [.appState(active: true, minimized: false)] + giveBack()
        case .inactive:
            return [.appState(active: false, minimized: false)]
        case .background:
            // The time covers the save too, which iOS could otherwise cut off a few seconds in
            var steps: [Step] = [.appState(active: false, minimized: true)]
            // The engine saves nothing with no game open, and says nothing of it: no `saveFinished` would come
            guard !open.isEmpty else {
                saving = false
                return steps + giveBack()
            }
            if !hasTime {
                hasTime = true
                steps.append(.askForTime)
            }
            steps.append(.save)
            saving = true
            return steps
        }
    }

    /// iOS is about to take the time back, with `connected` the games still connected: saved again, as a script may
    /// have changed something since, and the player told once a leaving.
    public func timeRunningOut(connected: [String]) -> [Step] {
        guard phase == .background else { return giveBack() }
        var steps: [Step] = [.save]
        if !connected.isEmpty && !warned {
            warned = true
            steps.append(.warnOfSuspension(games: connected))
        }
        return steps + giveBack()
    }

    /// The games connected changed while away: one connecting, by "Reconnect automatically" or a script, asks for
    /// time again; none left gives it back.
    public func connectionsChanged(connected: [String]) -> [Step] {
        guard phase == .background else { return [] }
        if connected.isEmpty { return saving ? [] : giveBack() }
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

    /// The engine's save ended, saved or not, with `connected` the games connected now: the time kept for it is given
    /// back once no game needs it either.
    public func saveFinished(connected: [String]) -> [Step] {
        saving = false
        guard phase == .background, connected.isEmpty else { return [] }
        return giveBack()
    }

    private func giveBack() -> [Step] {
        guard hasTime else { return [] }
        hasTime = false
        return [.giveBackTime]
    }
}
