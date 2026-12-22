import Observation

/// The game open in Mudlet on the paired PC, as an engine: what a `RemoteLink` brings goes to the frontend as this
/// device's own engine would tell it, so the game's screen draws both alike. The PC serves the main console's lines, the
/// input line and the game's connection, and nothing else (Android's docs/protocol.md, "Playing through Mudlet on a
/// PC"): the rest is refused here.
@MainActor @Observable
public final class RemoteEngine: IEngine {
    /// What the player is to be told that no frontend's call says
    public enum Notice: Sendable, Hashable {
        /// The PC's Mudlet is another run than the one before, whose lines the frontend still has: told before anything
        /// of the new one. Whoever follows the game's connection (`ConnectionWatch`) is to begin again here, or the new
        /// run's `disconnected` reads as a drop of the old one's
        case newRun
        /// That many lines came and went on the PC while this device was away, before the next one here
        case linesMissed(Int64)
        /// What the player did went nowhere, as there is no channel to the PC, or not all missed has come (`isCaughtUp`)
        case notConnected
        /// The PC refused what the player did, and why, in Mudlet's English words
        case refused(String)
    }

    public weak var frontend: (any IFrontend)?
    public var onNotice: (Notice) -> Void = { _ in }
    /// Given each change of the link's state
    public var onState: (RemoteLink.State) -> Void = { _ in }
    public let link: RemoteLink
    /// Whether all the PC had to say on this channel's start has come. Before, the lines are ones missed, not to be read
    /// out as news; the statuses may be the last channel's; and nothing the player does goes, as the game may have asked for a
    /// password meanwhile, which `send` would have Mudlet echo and keep in its history. So the input line is to ask
    /// this before it takes a line as sent
    public var isCaughtUp: Bool { link.state == .attached && replay == .over }
    /// Whether another game has just come to the front there, or the one there closed: a `connection` now is how that
    /// one's stands, and no change of the last one's. The PC says it with the game's name, or not at all where it is as
    /// the last one's was, and only then answers a ping
    public var frontJustChanged: Bool { frontPing != nil }
    private var frontPing: Int?
    private var profile = ""
    private var replay = Replay.coming
    private var pings = 0

    /// The start of a channel: `synced` ends it, but where the channel is slow Mudlet says so with lines up to its `seq`
    /// still to send, or none where a script deleted the last ones. It sends those before it answers a ping, unless
    /// there are too many for one go again: so an answer with no line before it says there are none left
    private enum Replay: Equatable {
        case coming
        case asked(upTo: Int64, ping: Int, lineSince: Bool)
        case over
    }
    /// Called as `isCaughtUp` turns true
    public var onCaughtUp: () -> Void = {}

    // The PC numbers each run's lines from 1, and a frontend knows a line by its number for as long as it shows it: so a
    // later run's go on from the last
    private var runStart: Int64 = 0
    private var newest: Int64 = 0
    private var attachedBefore = false
    /// The statuses the frontend has of this run
    private var statusKeys: Set<String> = []
    /// This channel's last `tail`, but for an empty one
    private var tail: RemoteMessage?
    private var showingTail: Task<Void, Never>?
    /// How long after a line its `tail` is waited for: the PC sends both at once
    static let tailWait = Duration.milliseconds(100)

    public init(link: RemoteLink) {
        self.link = link
        link.onMessage = { [weak self] in self?.take($0, sameRun: $1) }
        link.onState = { [weak self] state in
            // The frontend is left as it was: a masked line unmasked here would show the rest of a password typed on
            self?.replay = .coming
            self?.setTail(nil)
            self?.onState(state)
        }
    }

    private func take(_ message: RemoteMessage, sameRun: Bool) {
        switch message {
        case .hello:
            guard !sameRun else { break }
            runStart = newest
            // The new run says only what it has: with no profile open, nothing of a profile. Its connection it always
            // says itself
            for key in statusKeys where key != "connection" { frontend?.status(key, value: "") }
            statusKeys = []
            profile = ""
            // Last, as what is told of it may stop the link
            if attachedBefore { onNotice(.newRun) }
            attachedBefore = true
        case .line(let seq, let text, let runs, let isPrompt, let time, _):
            newest = max(newest, runStart + seq)
            frontend?.line(text, runs: runs, isPrompt: isPrompt, time: time, lineId: runStart + seq)
            // It may have stopped the link
            guard link.state == .attached else { break }
            showTailAgain()
            if case .asked(let upTo, let ping, _) = replay {
                if seq >= upTo { caughtUp() } else { replay = .asked(upTo: upTo, ping: ping, lineSince: true) }
            }
        case .lineUpdated(let seq, let text, let runs, let isPrompt):
            frontend?.lineUpdated(runStart + seq, text: text, runs: runs, isPrompt: isPrompt, deleted: false)
        case .lineDeleted(let seq):
            frontend?.lineUpdated(runStart + seq, text: "", runs: [], isPrompt: false, deleted: true)
        case .tail(let text, let runs, let isPrompt, let time):
            setTail(text.isEmpty ? nil : message)
            frontend?.tail(text, runs: runs, isPrompt: isPrompt, time: time)
        case .clear:
            setTail(nil)
            frontend?.cleared()
        case .gap(let skipped): onNotice(.linesMissed(skipped))
        case .status("sendError", let why): onNotice(.refused(why))
        case .status(let key, let value):
            statusKeys.insert(key)
            if key == "profile", value != profile {
                profile = value
                pings += 1
                frontPing = pings
                link.send(.ping(pings))
            }
            frontend?.status(key, value: value)
        case .hiddenInput(let wanted): frontend?.hiddenInput(wanted)
        case .error(let why): onNotice(.refused(why))
        case .synced(let seq): if newest >= runStart + seq { caughtUp() } else { askWhetherMoreComes(upTo: seq) }
        case .pong(let id):
            if id == frontPing { frontPing = nil }
            guard case .asked(let upTo, id, let lineSince) = replay else { break }
            if lineSince { askWhetherMoreComes(upTo: upTo) } else { caughtUp() }
        // The link ends on a replaced, and hands none on
        case .replaced, .unknown: break
        }
    }

    private func setTail(_ tail: RemoteMessage?) {
        self.tail = tail
        showingTail?.cancel()
    }

    /// The PC sends the line being written only as it changes, and a frontend drops it at each finished one: a prompt
    /// written again as it was is shown again here, once no other has come for the lines before it
    private func showTailAgain() {
        showingTail?.cancel()
        guard case .tail(let text, let runs, let isPrompt, let time)? = tail else { return }
        showingTail = Task { [weak self] in
            try? await Task.sleep(for: Self.tailWait)
            // A stop() tells nothing, so did not cancel this
            guard !Task.isCancelled, let self, self.link.state == .attached else { return }
            self.frontend?.tail(text, runs: runs, isPrompt: isPrompt, time: time)
        }
    }

    private func askWhetherMoreComes(upTo seq: Int64) {
        pings += 1
        replay = .asked(upTo: seq, ping: pings, lineSince: false)
        link.send(.ping(pings))
    }

    private func caughtUp() {
        replay = .over
        // A channel that ended before it answered: this one has said all of that
        frontPing = nil
        onCaughtUp()
    }

    /// Connects to the address the PC's own profile has, whatever is given: the PC takes no other
    public func connectTo(host: String, port: Int, tls: Bool?) { ask(.connect) }
    public func disconnectFromGame() { ask(.disconnect) }
    public func send(_ line: String) { ask(.send(line)) }
    public func sendHidden(_ line: String) { ask(.sendHidden(line)) }
    public func dismissHidden() { ask(.dismissHidden) }

    /// What the player does goes only once the PC has said what it is done to: another game than the one still on screen
    /// may be in front there now
    private func ask(_ request: RemoteRequest) {
        if !isCaughtUp || !link.send(request) { onNotice(.notConnected) }
    }

    // What the PC does not serve

    static let notServed = EngineRefusal("Mudlet on a PC does not serve this to a phone")

    public func complete(_ text: String, fromHistory: Bool) -> String { "" }
    public func history() -> [String] { [] }
    @discardableResult public func runLua(_ code: String) -> Bool { false }
    /// Mudlet on the PC wraps its lines at its own width
    public func setScreenSize(columns: Int, rows: Int) {}
    public func windowText(_ window: String, first: Int, count: Int) -> WindowText? { nil }
    public func checkLua(_ code: String) -> LuaProblem? { nil }
    public func errorConsole() -> [ErrorConsoleEntry] { [] }
    public func clearErrorConsole() {}

    public func link(window: String, id: Int) throws(EngineRefusal) -> ConsoleLink { throw Self.notServed }
    public func followLink(window: String, id: Int, item: Int?) throws(EngineRefusal) { throw Self.notServed }
    public func setMainWindowSize(width: Int, height: Int) throws(EngineRefusal) { throw Self.notServed }
    public func setMainWindowDevice(_ device: MainWindowDevice) throws(EngineRefusal) { throw Self.notServed }
    public func placeUserWindow(_ name: String, geometry: Rect, floating: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func closeUserWindow(_ name: String) throws(EngineRefusal) { throw Self.notServed }
    public func sendWindowCommandLine(_ name: String, text: String) throws(EngineRefusal) { throw Self.notServed }
    public func setTextBoxText(_ name: String, text: String) throws(EngineRefusal) -> String { throw Self.notServed }
    public func selectFrameTab(_ name: String) throws(EngineRefusal) { throw Self.notServed }
    public func followLabelLink(_ label: String, href: String) throws(EngineRefusal) { throw Self.notServed }
    public func pointer(window: String, event: PointerEvent) throws(EngineRefusal) { throw Self.notServed }
    public func image(path: String, size: Size, frame: Int?) throws(EngineRefusal) -> PngImage { throw Self.notServed }
    public func pressButton(_ id: Int) throws(EngineRefusal) { throw Self.notServed }
    public func activateCommand(_ id: Int) throws(EngineRefusal) { throw Self.notServed }
    public func pressKey(_ key: Int, modifiers: Int, text: String?) throws(EngineRefusal) -> KeyPressResult { throw Self.notServed }
    public func mapPointer(_ event: PointerEvent) throws(EngineRefusal) { throw Self.notServed }
    public func setMapViewOnly(_ viewOnly: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal) { throw Self.notServed }
    public func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal) { throw Self.notServed }
    public func appMapPointer(_ event: PointerEvent) throws(EngineRefusal) { throw Self.notServed }
    public func findRooms(_ text: String) throws(EngineRefusal) -> RoomList { throw Self.notServed }
    public func showRoom(_ map: MapTarget, room: Int) throws(EngineRefusal) { throw Self.notServed }
    public func moveMap(_ map: MapTarget, pan: Point, zoom: Double, about: Point, seq: Int64) throws(EngineRefusal) { throw Self.notServed }
    public func followPlayer(_ map: MapTarget) throws(EngineRefusal) { throw Self.notServed }
    public func showMapLevel(_ map: MapTarget, level: Int) throws(EngineRefusal) { throw Self.notServed }
    public func showMapArea(_ map: MapTarget, area: Int) throws(EngineRefusal) { throw Self.notServed }
    public func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails { throw Self.notServed }
    public func walkToRoom(_ room: Int) throws(EngineRefusal) { throw Self.notServed }
    public func mapAreas() throws(EngineRefusal) -> [MapAreaInfo] { throw Self.notServed }
    public func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails { throw Self.notServed }
    public func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails { throw Self.notServed }
    public func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails { throw Self.notServed }
    public func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails { throw Self.notServed }
    public func deleteRoom(_ room: Int) throws(EngineRefusal) { throw Self.notServed }
    public func setPlayerRoom(_ room: Int) throws(EngineRefusal) { throw Self.notServed }
    public func renameArea(_ area: Int, name: String) throws(EngineRefusal) { throw Self.notServed }
    public func mapEnvs() throws(EngineRefusal) -> [MapEnvInfo] { throw Self.notServed }
    public func downloadMap() throws(EngineRefusal) { throw Self.notServed }
    public func cancelMapDownload() throws(EngineRefusal) { throw Self.notServed }
    public func answerSecureOffer(_ accept: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func setScriptsStopped(_ stopped: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func setTimeStamps(_ shown: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func setReplayRecording(_ record: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func playReplay(_ path: String) throws(EngineRefusal) { throw Self.notServed }
    public func setReplayPaused(_ paused: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func stopReplay() throws(EngineRefusal) { throw Self.notServed }
    public func changeReplaySpeed(faster: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func dropOnMainConsole(paths: [String], text: String, x: Int, y: Int) throws(EngineRefusal) { throw Self.notServed }
    public func loadMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal) { throw Self.notServed }
    public func saveMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal) { throw Self.notServed }
    public func cancelMapFile() {}
    /// No call here waits for an engine: what goes to the PC is sent, and this device's own is another
    public var isFree: Bool { true }
    public func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void) { call() }
    public func deleteMap() throws(EngineRefusal) { throw Self.notServed }
    public func proxy() throws(EngineRefusal) -> Proxy { throw Self.notServed }
    public func setProxy(_ proxy: Proxy) throws(EngineRefusal) { throw Self.notServed }
    public func settings(_ keys: [String]) throws(EngineRefusal) -> [String: Variant] { throw Self.notServed }
    public func setSettings(_ values: [String: Variant]) throws(EngineRefusal) -> [String: String] { throw Self.notServed }
    public func scriptItems(_ kind: ScriptItemKind) throws(EngineRefusal) -> [ScriptItemInfo] { throw Self.notServed }
    public func scriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) -> [String: Variant] { throw Self.notServed }
    public func addScriptItem(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int { throw Self.notServed }
    public func editScriptItem(_ kind: ScriptItemKind, item: Int, fields: [String: Variant]) throws(EngineRefusal) { throw Self.notServed }
    public func enableScriptItem(_ kind: ScriptItemKind, item: Int, enabled: Bool) throws(EngineRefusal) { throw Self.notServed }
    public func moveScriptItem(_ kind: ScriptItemKind, item: Int, parent: Int, position: Int) throws(EngineRefusal) { throw Self.notServed }
    public func deleteScriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) { throw Self.notServed }
    public func searchScriptItems(_ text: String, caseSensitive: Bool, wholeWord: Bool, limit: Int) throws(EngineRefusal) -> ScriptSearch { throw Self.notServed }
    public func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables { throw Self.notServed }
    public func packages() throws(EngineRefusal) -> [PackageInfo] { throw Self.notServed }
    public func installPackage(_ path: String) throws(EngineRefusal) { throw Self.notServed }
    public func uninstallPackage(_ name: String) throws(EngineRefusal) { throw Self.notServed }
}
