import Foundation
import MudletCore

/// One profile's session without libmudlet: it plays a FakeGame to its frontend, synchronously, so that a test reads
/// what the frontend got right after the call, and keeps what it was asked. What the fake does not model throws an
/// EngineRefusal naming the call.
@MainActor
public final class FakeEngine: IEngine {
    public enum Connection: Sendable, Hashable { case disconnected, connected }
    enum Login { case name, password, playing }

    /// Weak, as an IEngineHost holds its frontend and the frontend its session
    public weak var frontend: (any IFrontend)?
    public var game: FakeGame
    /// Mudlet's default colour for the commands it echoes, QColor(113, 113, 0)
    public var echoColor = ColorRun.rgb(0x717100)
    public private(set) var connection = Connection.disconnected
    private var login = Login.playing
    private var hidden = false
    private var errorCount: Int64 = 0
    private var nextLineId: Int64 = 1
    /// What the fake was asked, in order, for a test to check
    public private(set) var sent: [String] = []
    public private(set) var sentHidden: [String] = []
    public private(set) var luaRun: [String] = []
    /// What runLua answers: false as an engine whose profile has gone would
    public var luaReaches = true
    public private(set) var calls: [String] = []
    private var historyLines: [String] = []
    /// The links the console's runs name, by id, over the game's own, and each console window's rows, by name
    public var links: [Int: ConsoleLink] = [:]
    /// Those of the links that send GMCP, which is off for the connection
    public var gmcpLinks: Set<Int> = []
    public private(set) var windowRows: [String: [WindowText.Row]] = [:]
    private var bars: [ButtonBar] = []
    public private(set) var screenSize = Size.zero
    /// What Tab makes of a line, none for any other
    public var completions: [String: String] = [:]
    public private(set) var mainWindowSize = Size.zero
    public private(set) var mainWindowDevice = MainWindowDevice()
    /// The keys a binding of the profile takes, which pressKey runs; any other it gives back as noBinding
    public var keyBindings: Set<KeyBinding> = []
    /// The command each of the bindings sends, if any
    public var boundCommand: String?
    public var proxySettings = Proxy()
    /// proxy() refuses, as an engine that could not read it
    public var refusesProxy = false
    /// setTextBoxText() refuses, as an engine stopping or a box just closed
    public var refusesTextBoxText = false
    public var configValues: [String: Variant] = [:]
    public private(set) var timeStamps = false
    public private(set) var scriptsAreStopped = false
    public private(set) var errors: [ErrorConsoleEntry] = []
    /// The profile's script items and Lua variables
    public let scripts = FakeScripts()
    /// The profile's packages
    public let packageStore = FakePackages()
    /// The profile's map, which answers the map's calls; without one they throw, but mapAreas and mapEnvs, which are
    /// empty, and setAppMapSize, whose size the next map is drawn at
    public var map: FakeMapSession? {
        didSet {
            map?.frontend = { [weak self] in self?.frontend }
            if let appMapSize { try? map?.setAppMapSize(appMapSize.size, scale: appMapSize.scale) }
        }
    }
    /// Whether setAppMapSize throws, as the engine's does for a map too large
    public var refusesAppMapSize = false
    private var appMapSize: (size: Size, scale: Double)?
    /// The clock the lines are stamped with, in milliseconds since the epoch
    public var now: () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }

    public init(game: FakeGame = .demo, frontend: (any IFrontend)? = nil) {
        self.game = game
        self.frontend = frontend
    }

    // MARK: Driving it

    /// Plays these steps to the frontend now, as if the game sent them
    public func play(_ steps: [FakeOutput]) {
        for step in steps {
            play(step)
        }
    }

    public func play(_ step: FakeOutput) {
        switch step {
        case let .line(text):
            emitLine(text, isPrompt: false)
        case let .prompt(text):
            emitLine(text, isPrompt: true)
        case let .tail(text):
            frontend?.tail(text.text, runs: text.runs, isPrompt: false, time: now())
        case let .status(key, value):
            frontend?.status(key, value: value)
        case let .hiddenInput(wanted):
            hidden = wanted
            frontend?.hiddenInput(wanted)
        case let .notify(title, text):
            frontend?.notify(title: title, text: text, expireMs: 0)
        case let .announce(text, assertive):
            frontend?.announce(text, assertive: assertive)
        case let .attention(ms):
            frontend?.attention(ms)
        case let .windows(windows, labels, textBoxes):
            shownWindows = (windows, labels, textBoxes)
            frontend?.windows(windows, labels: labels, textBoxes: textBoxes)
        case let .windowLine(window, text):
            windowRows[window, default: []].append(WindowText.Row(text: text.text, runs: text.runs.map(Self.windowRun)))
            if let rows = windowText(window, first: -WindowText.recentRows, count: WindowText.recentRows) {
                frontend?.windowText(window, text: rows)
            }
        case let .buttonBars(newBars):
            bars = newBars
            frontend?.buttonBars(newBars)
        case .clear:
            frontend?.cleared()
        case .disconnect:
            drop()
        case let .later(milliseconds, steps):
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(milliseconds))
                self?.play(steps)
            }
        }
    }

    /// A window's fg is always a colour, as IFrontend's WindowText says, so the default is given as light grey
    private static func windowRun(_ run: ColorRun) -> ColorRun {
        var run = run
        if run.fg == -1 {
            run.fg = ColorRun.rgb(0xC0C0C0)
        }
        return run
    }

    private func emitLine(_ text: FakeText, isPrompt: Bool) {
        let id = nextLineId
        nextLineId += 1
        frontend?.line(text.text, runs: text.runs, isPrompt: isPrompt, time: now(), lineId: id)
    }

    private func drop() {
        guard connection == .connected else { return }
        connection = .disconnected
        if hidden {
            hidden = false
            frontend?.hiddenInput(false)
        }
        frontend?.status("connection", value: "disconnected")
    }

    private func refuse(_ call: String = #function) -> EngineRefusal {
        calls.append(call)
        return EngineRefusal("the fake engine has no \(call)")
    }

    // MARK: IEngine

    public func connectTo(host: String, port: Int, tls: Bool?) {
        calls.append("connectTo(\(host):\(port))")
        guard connection == .disconnected else {
            frontend?.status("connection", value: "error: already connected")
            return
        }
        frontend?.status("connection", value: "connecting \(host):\(port)")
        connection = .connected
        login = game.askPassword == nil ? .playing : .name
        frontend?.status("connection", value: "connected")
        play(game.greeting)
    }

    public func send(_ line: String) {
        guard connection == .connected else {
            frontend?.status("sendError", value: "not connected")
            return
        }
        sent.append(line)
        // At the password prompt the game takes any line as the password, which ends its hiding as sendHidden's does;
        // and the game's echo is off, so the engine neither echoes it nor keeps it in the history
        if login == .password {
            login = .playing
            if hidden {
                hidden = false
                frontend?.hiddenInput(false)
            }
            play(game.afterPassword)
            return
        }
        if !line.isEmpty {
            historyLines.removeAll { $0 == line }
            historyLines.insert(line, at: 0)
            frontend?.history(historyLines)
        }
        emitLine(FakeText(line, fg: echoColor), isPrompt: false)
        if login == .name, let ask = game.askPassword {
            login = .password
            play(ask)
            return
        }
        play(game.responses[line.trimmingCharacters(in: .whitespaces)] ?? game.otherwise)
    }

    public func sendHidden(_ line: String) {
        guard connection == .connected, hidden else {
            frontend?.status("sendError", value: "input is not hidden")
            return
        }
        sentHidden.append(line)
        if login == .playing, let answer = game.hiddenAnswer {
            play(answer)
            return
        }
        hidden = false
        frontend?.hiddenInput(false)
        if login == .password {
            login = .playing
            play(game.afterPassword)
        }
    }

    public func dismissHidden() {
        guard hidden else {
            frontend?.status("sendError", value: "input is not hidden")
            return
        }
        hidden = false
        frontend?.hiddenInput(false)
    }

    public func complete(_ text: String, fromHistory: Bool) -> String {
        guard fromHistory else { return completions[text] ?? "" }
        return historyLines.first { $0.hasPrefix(text) } ?? ""
    }

    public func history() -> [String] { historyLines }

    public func disconnectFromGame() {
        calls.append("disconnectFromGame")
        drop()
    }

    @discardableResult public func runLua(_ code: String) -> Bool {
        luaRun.append(code)
        frontend?.status("luaResult", value: "")
        if luaReaches { setFontSize(code) }
        return luaReaches
    }

    /// The windows as last played, which a console's new font size is given in
    private var shownWindows: (windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo])?

    // The size the app's ConsoleZoom.setFontSizeLua gives a console, which the engine reports as the windows anew
    private func setFontSize(_ code: String) {
        guard var shown = shownWindows,
            let match = code.firstMatch(of: /local name, size = "((?:[^"\\]|\\.)*)", (\d+)\n/),
            let size = Double(match.2),
            let index = shown.windows.firstIndex(where: { $0.name == String(match.1) && $0.console != nil })
        else { return }
        shown.windows[index].fontSize = size
        play(.windows(shown.windows, labels: shown.labels, textBoxes: shown.textBoxes))
    }

    public func setScreenSize(columns: Int, rows: Int) {
        screenSize = Size(width: columns, height: rows)
    }

    public func link(window: String, id: Int) throws(EngineRefusal) -> ConsoleLink {
        guard window.isEmpty || window == "main", let link = links[id] ?? game.links[id]?.info else {
            throw EngineRefusal("unknown")
        }
        return link
    }

    public func followLink(window: String, id: Int, item: Int?) throws(EngineRefusal) {
        let link = try link(window: window, id: id)
        if link.disabled {
            throw EngineRefusal("disabled")
        }
        if gmcpLinks.contains(id) {
            throw EngineRefusal(UnsentLink.reason)
        }
        calls.append("followLink(\(id))")
        if let sends = game.links[id]?.sends, let command = sends.dropFirst(item ?? 0).first {
            send(command)
        }
    }

    public func setMainWindowSize(width: Int, height: Int) throws(EngineRefusal) {
        mainWindowSize = Size(width: width, height: height)
    }

    public func setMainWindowDevice(_ device: MainWindowDevice) throws(EngineRefusal) {
        mainWindowDevice = device
    }

    public func windowText(_ window: String, first: Int, count: Int) -> WindowText? {
        guard let rows = windowRows[window] else { return nil }
        let start = max(0, first < 0 ? rows.count + first : first)
        let end = min(rows.count, start + max(0, count))
        return WindowText(lineCount: rows.count, first: start, rows: start < end ? Array(rows[start..<end]) : [])
    }

    public func placeUserWindow(_ name: String, geometry: Rect, floating: Bool) throws(EngineRefusal) {
        calls.append("placeUserWindow(\(name), \(geometry.x),\(geometry.y) \(geometry.width)x\(geometry.height), \(floating))")
    }

    public func closeUserWindow(_ name: String) throws(EngineRefusal) { calls.append("closeUserWindow(\(name))") }

    public func sendWindowCommandLine(_ name: String, text: String) throws(EngineRefusal) {
        calls.append("sendWindowCommandLine(\(name), \(text))")
    }

    /// Keeps the text as plain text, as Mudlet's text box does
    public func setTextBoxText(_ name: String, text: String) throws(EngineRefusal) -> String {
        calls.append("setTextBoxText(\(name), \(text))")
        if refusesTextBoxText { throw EngineRefusal("refused") }
        return text
    }

    public func selectFrameTab(_ name: String) throws(EngineRefusal) { calls.append("selectFrameTab(\(name))") }

    public func followLabelLink(_ label: String, href: String) throws(EngineRefusal) {
        calls.append("followLabelLink(\(label), \(href))")
        onLabelLink?(label, href)
    }

    /// Called with each link of a label followed
    public var onLabelLink: ((String, String) -> Void)?

    /// The pointer events IEngine.pointer refuses
    public var refusedPointer: Set<PointerEvent.Kind> = []

    public func pointer(window: String, event: PointerEvent) throws(EngineRefusal) {
        guard !refusedPointer.contains(event.kind) else { throw refuse() }
        let at = event.position
        calls.append("pointer(\(window), \(event.kind) \(at.x),\(at.y) \(event.button)/\(event.buttons))")
        onPointer?(window, event)
    }

    /// Called with each pointer event taken, as a label's callbacks would run
    public var onPointer: ((String, PointerEvent) -> Void)?

    /// The images IEngine.image gives, by path, whatever the size or frame asked
    public var images: [String: PngImage] = [:]

    public func image(path: String, size: Size, frame: Int?) throws(EngineRefusal) -> PngImage {
        calls.append("image(\(path))")
        guard let image = images[path] else { throw EngineRefusal("no such file") }
        return image
    }

    /// Sends the button's name, as the demo's buttons are commands
    public func pressButton(_ id: Int) throws(EngineRefusal) {
        func find(_ buttons: [BarButton]) -> BarButton? {
            for button in buttons {
                if button.id == id { return button }
                if let found = find(button.children) { return found }
            }
            return nil
        }
        guard let button = bars.lazy.compactMap({ find($0.buttons) }).first else { throw EngineRefusal("unknown") }
        send(button.name)
    }

    public func activateCommand(_ id: Int) throws(EngineRefusal) { throw refuse() }

    public func pressKey(_ key: Int, modifiers: Int, text: String?) throws(EngineRefusal) -> KeyPressResult {
        calls.append("pressKey(\(key), \(modifiers), \(text ?? "nil"))")
        guard keyBindings.contains(KeyBinding(key: key, modifiers: modifiers)) else { return .noBinding }
        if let boundCommand { send(boundCommand) }
        return .bindingRan
    }

    public func mapPointer(_ event: PointerEvent) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.pointer(.mapper, event: event) }
    public func setMapViewOnly(_ viewOnly: Bool) throws(EngineRefusal) { guard let map else { throw refuse() }; map.setMapViewOnly(viewOnly) }
    public func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal) {
        guard let map else { throw refuse() }
        calls.append("setMapScale(\(scale), \(density))")
        try map.setMapScale(scale, density: density)
    }
    public func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal) {
        if refusesAppMapSize { throw refuse() }
        try map?.setAppMapSize(size, scale: scale)
        // Taken with no map too, as the engine keeps it for when there is one
        appMapSize = (size, scale)
    }
    public func appMapPointer(_ event: PointerEvent) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.pointer(.app, event: event) }
    public func findRooms(_ text: String) throws(EngineRefusal) -> RoomList { guard let map else { throw refuse() }; return map.findRooms(text) }
    public func showRoom(_ target: MapTarget, room: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.showRoom(target, room: room) }
    public func moveMap(_ target: MapTarget, pan: Point, zoom: Double, about: Point, seq: Int64) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.moveMap(target, pan: pan, zoom: zoom, about: about, seq: seq) }
    public func followPlayer(_ target: MapTarget) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.followPlayer(target) }
    public func showMapLevel(_ target: MapTarget, level: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.showMapLevel(target, level: level) }
    public func showMapArea(_ target: MapTarget, area: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.showMapArea(target, area: area) }
    public func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails { guard let map else { throw refuse() }; return try map.roomInfo(room) }
    public func walkToRoom(_ room: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.walkToRoom(room) }
    public func mapAreas() throws(EngineRefusal) -> [MapAreaInfo] { map?.mapAreas() ?? [] }
    public func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails { guard let map else { throw refuse() }; return try map.editRoom(room, edit: edit) }
    public func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails { guard let map else { throw refuse() }; return try map.setRoomExit(room, direction: direction, to: to, bothWays: bothWays) }
    public func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails { guard let map else { throw refuse() }; return try map.lockRoomExit(room, direction: direction, locked: locked) }
    public func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails { guard let map else { throw refuse() }; return try map.addRoom(beside: beside, direction: direction) }
    public func deleteRoom(_ room: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.deleteRoom(room) }
    public func setPlayerRoom(_ room: Int) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.setPlayerRoom(room) }
    public func renameArea(_ area: Int, name: String) throws(EngineRefusal) { guard let map else { throw refuse() }; try map.renameArea(area, name: name) }
    public func mapEnvs() throws(EngineRefusal) -> [MapEnvInfo] { map?.mapEnvs() ?? [] }
    public func downloadMap() throws(EngineRefusal) { guard let map else { throw refuse() }; try map.downloadMap() }
    public func cancelMapDownload() throws(EngineRefusal) { guard let map else { throw refuse() }; try map.cancelMapDownload() }
    /// Whether the game has offered its secure port, for an answer to take: Mudlet ends the connection at either, to
    /// connect again, which the fake leaves to the test
    public var secureOffer = false
    public func answerSecureOffer(_ accept: Bool) throws(EngineRefusal) {
        guard secureOffer else { throw refuse() }
        secureOffer = false
        calls.append("answerSecureOffer(\(accept))")
        drop()
    }

    public func setScriptsStopped(_ stopped: Bool) throws(EngineRefusal) {
        guard stopped != scriptsAreStopped else { return }
        scriptsAreStopped = stopped
        frontend?.scriptsStopped(stopped)
    }

    public func setTimeStamps(_ shown: Bool) throws(EngineRefusal) {
        guard shown != timeStamps else { return }
        timeStamps = shown
        frontend?.status("timeStamps", value: shown ? "true" : "false")
    }

    public func setReplayRecording(_ record: Bool) throws(EngineRefusal) { throw refuse() }
    public func playReplay(_ path: String) throws(EngineRefusal) { throw refuse() }
    public func setReplayPaused(_ paused: Bool) throws(EngineRefusal) { throw refuse() }
    public func stopReplay() throws(EngineRefusal) { throw refuse() }
    public func changeReplaySpeed(faster: Bool) throws(EngineRefusal) { throw refuse() }
    public func dropOnMainConsole(paths: [String], text: String, x: Int, y: Int) throws(EngineRefusal) { throw refuse() }
    public func loadMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal) {
        guard let map else { throw refuse() }
        map.loadMapFile(path, answered: answered)
    }
    public func cancelMapFile() { map?.cancelMapFile() }
    public var isFree: Bool { map?.hasFile != true }
    public func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void) {
        if let map { map.whenFree(key, call) } else { call() }
    }
    public func saveMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal) {
        guard let map else { throw refuse() }
        map.saveMapFile(path, answered: answered)
    }
    public func deleteMap() throws(EngineRefusal) { throw refuse() }

    public func proxy() throws(EngineRefusal) -> Proxy {
        if refusesProxy { throw refuse() }
        return proxySettings
    }

    public func setProxy(_ proxy: Proxy) throws(EngineRefusal) {
        proxySettings = proxy
    }

    public func settings(_ keys: [String]) throws(EngineRefusal) -> [String: Variant] {
        configValues.filter { keys.contains($0.key) }
    }

    /// Takes a key that configValues already holds, with a value of the same kind
    public func setSettings(_ values: [String: Variant]) throws(EngineRefusal) -> [String: String] {
        var refused: [String: String] = [:]
        for (key, value) in values {
            guard let old = configValues[key] else {
                refused[key] = "unknown key"
                continue
            }
            switch (old, value) {
            case (.bool, .bool), (.int, .int), (.double, .double), (.string, .string), (.list, .list), (.map, .map):
                configValues[key] = value
            default:
                refused[key] = "wrong type"
            }
        }
        return refused
    }

    public func scriptItems(_ kind: ScriptItemKind) throws(EngineRefusal) -> [ScriptItemInfo] { scripts.list(kind) }

    public func scriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) -> [String: Variant] {
        if let refusal = scripts.refusesFields { throw EngineRefusal(refusal) }
        return try scripts.fields(kind, item)
    }

    public func addScriptItem(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int {
        try scripts.add(kind, parent: parent, position: position, folder: folder, name: name)
    }

    public func editScriptItem(_ kind: ScriptItemKind, item: Int, fields: [String: Variant]) throws(EngineRefusal) {
        try scripts.edit(kind, item, fields: fields)
    }

    public func enableScriptItem(_ kind: ScriptItemKind, item: Int, enabled: Bool) throws(EngineRefusal) {
        try scripts.enable(kind, item, enabled)
    }

    public func moveScriptItem(_ kind: ScriptItemKind, item: Int, parent: Int, position: Int) throws(EngineRefusal) {
        try scripts.move(kind, item, parent: parent, position: position)
    }

    public func deleteScriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) {
        try scripts.delete(kind, item)
    }

    public func searchScriptItems(_ text: String, caseSensitive: Bool, wholeWord: Bool, limit: Int) throws(EngineRefusal) -> ScriptSearch {
        scripts.search(text, caseSensitive: caseSensitive, limit: limit)
    }

    public func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables {
        try scripts.variables(path, showHidden: showHidden)
    }

    public func packages() throws(EngineRefusal) -> [PackageInfo] { try packageStore.list() }
    public func installPackage(_ path: String) throws(EngineRefusal) { try packageStore.install(path, frontend: frontend) }
    public func uninstallPackage(_ name: String) throws(EngineRefusal) { try packageStore.uninstall(name, frontend: frontend) }
    public func checkLua(_ code: String) -> LuaProblem? { scripts.luaCheck(code) }

    /// Adds an entry to the error console, as a Lua error would, and tells the frontend
    public func addError(_ message: String) {
        // Counting on through a clear, as the engine does
        errorCount += 1
        let entry = ErrorConsoleEntry(n: errorCount, at: now(), message: message)
        errors.append(entry)
        frontend?.errorConsoleEntry(entry)
    }

    public func errorConsole() -> [ErrorConsoleEntry] { errors }

    public func clearErrorConsole() {
        errors.removeAll()
        frontend?.errorConsoleCleared()
    }
}
