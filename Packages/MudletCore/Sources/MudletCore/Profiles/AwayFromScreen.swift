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
        /// `IEngineControl.save`: iOS may end a suspended app without a word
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

    public init() {}

    /// The scene moved to `phase`, with `connected` the games connected now. Inactive is the app switcher or a call
    /// over it: still on screen, so the games count as seen there, as desktop Mudlet's window behind another.
    public func phaseChanged(to new: Phase, connected: [String]) -> [Step] {
        guard new != phase else { return [] }
        let old = phase
        phase = new
        switch new {
        case .active:
            warned = false
            return [.appState(active: true, minimized: false)] + giveBack()
        case .inactive:
            return old == .active ? [.appState(active: false, minimized: false)] : []
        case .background:
            var steps: [Step] = [.appState(active: false, minimized: true), .save]
            if !connected.isEmpty && !hasTime {
                hasTime = true
                steps.append(.askForTime)
            }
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

    /// The last game closed or disconnected while away: the time is not needed any more.
    public func nothingConnected() -> [Step] {
        giveBack()
    }

    private func giveBack() -> [Step] {
        guard hasTime else { return [] }
        hasTime = false
        return [.giveBackTime]
    }
}
