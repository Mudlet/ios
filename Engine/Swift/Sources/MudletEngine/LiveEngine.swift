internal import CxxStdlib
import Foundation
import MudletCore
internal import MudletBridge

/// MudletCore's IEngine for one open profile, over the bridge: what the bridge carries goes to the engine's thread and
/// waits for it there.
@MainActor
public final class LiveEngine: IEngine {
    private weak var control: LiveEngineControl?
    private let profileName: std.string
    /// The id of the map file the bridge loads or saves, for cancelMapFile(); one at a time
    private var mapFile: Int64?

    init(control: LiveEngineControl, profile: String) {
        self.control = control
        profileName = std.string(profile)
    }

    private var stopped: EngineRefusal {
        EngineRefusal("the engine has stopped")
    }


    public func connectTo(host: String, port: Int, tls: Bool?) {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.connectTo(running, profileName, std.string(host), Int32(clamping: port), tls.map { $0 ? 1 : 0 } ?? -1)
    }

    public func send(_ line: String) {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.send(running, profileName, std.string(line))
    }

    public func sendHidden(_ line: String) {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.sendHidden(running, profileName, std.string(line))
    }

    public func dismissHidden() {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.dismissHidden(running, profileName)
    }

    public func complete(_ text: String, fromHistory: Bool) -> String {
        guard let running = control?.running else { return "" }
        return String(mudlet_bridge.complete(running, profileName, std.string(text), fromHistory))
    }

    public func history() -> [String] {
        guard let running = control?.running else { return [] }
        return mudlet_bridge.history(running, profileName).map { String($0) }
    }

    public func disconnectFromGame() {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.disconnectFromGame(running, profileName)
    }

    @discardableResult public func runLua(_ code: String) -> Bool {
        guard let running = control?.running else { return false }
        return String(mudlet_bridge.runLua(running, profileName, std.string(code))).isEmpty
    }

    public func setScreenSize(columns: Int, rows: Int) {
        guard let running = control?.running else { return }
        if putOff("screen", { $0.setScreenSize(columns: columns, rows: rows) }) { return }
        _ = mudlet_bridge.setScreenSize(running, profileName, Int32(clamping: columns), Int32(clamping: rows))
    }

    public func link(window: String, id: Int) throws(EngineRefusal) -> ConsoleLink {
        guard let running = control?.running else { throw stopped }
        var found = mudlet_bridge.Link()
        try EngineRefusal.check(String(mudlet_bridge.link(running, profileName, std.string(window), Int32(clamping: id),
                                                          &found)))
        return ConsoleLink(
            tooltip: String(found.tooltip), menu: found.menu, menuTitle: String(found.menuTitle),
            items: found.items.map { ConsoleLink.Item(label: String($0.label), enabled: $0.enabled, separator: $0.separator) },
            spoiler: found.spoiler, revealed: found.revealed, disabled: found.disabled, concealed: found.concealed,
            visited: found.visited, selected: found.selected, fg: found.hasFg ? Int(found.fg) : nil,
            bg: found.hasBg ? Int(found.bg) : nil, styles: found.hasStyles ? TextAttributes(rawValue: Int(found.styles)) : nil)
    }

    public func followLink(window: String, id: Int, item: Int?) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.followLink(running, profileName, std.string(window), Int32(clamping: id),
                                                                item.map { Int32(clamping: $0) } ?? -1)))
    }

    public func setMainWindowSize(width: Int, height: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        if putOff("main", { try? $0.setMainWindowSize(width: width, height: height) }) { return }
        try EngineRefusal.check(String(mudlet_bridge.setMainWindowSize(running, profileName, Int32(clamping: width),
                                                                       Int32(clamping: height))))
    }

    public func setMainWindowDevice(_ device: MainWindowDevice) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        if putOff("device", { try? $0.setMainWindowDevice(device) }) { return }
        try EngineRefusal.check(String(mudlet_bridge.setMainWindowDevice(running, profileName,
                                                                         mudlet_bridge.MainWindowDevice(device))))
    }

    public func windowText(_ window: String, first: Int, count: Int) -> WindowText? {
        guard let running = control?.running else { return nil }
        var text = mudlet_bridge.WindowText()
        guard mudlet_bridge.windowText(running, profileName, std.string(window), Int32(clamping: first),
                                       Int32(clamping: count), &text) else { return nil }
        return WindowText(text)
    }

    public func placeUserWindow(_ name: String, geometry: Rect, floating: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        if putOff("window " + name, { try? $0.placeUserWindow(name, geometry: geometry, floating: floating) }) { return }
        try EngineRefusal.check(String(mudlet_bridge.placeUserWindow(running, profileName, std.string(name),
                                                                     mudlet_bridge.Rect(geometry), floating)))
    }

    public func closeUserWindow(_ name: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.closeUserWindow(running, profileName, std.string(name))))
    }

    public func sendWindowCommandLine(_ name: String, text: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.sendWindowCommandLine(running, profileName, std.string(name),
                                                                           std.string(text))))
    }

    public func setTextBoxText(_ name: String, text: String) throws(EngineRefusal) -> String {
        guard let running = control?.running else { throw stopped }
        var held = std.string(text)
        try EngineRefusal.check(String(mudlet_bridge.setTextBoxText(running, profileName, std.string(name), &held)))
        return String(held)
    }

    public func selectFrameTab(_ name: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.selectFrameTab(running, profileName, std.string(name))))
    }

    public func followLabelLink(_ label: String, href: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.followLabelLink(running, profileName, std.string(label),
                                                                     std.string(href))))
    }

    public func pointer(window: String, event: PointerEvent) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.pointer(running, profileName, std.string(window),
                                                             mudlet_bridge.PointerEvent(event))))
    }

    public func image(path: String, size: Size, frame: Int?) throws(EngineRefusal) -> PngImage {
        guard let running = control?.running else { throw stopped }
        var found = mudlet_bridge.PngImage()
        try EngineRefusal.check(String(mudlet_bridge.image(running, profileName, std.string(path), mudlet_bridge.Size(size),
                                                           frame.map { Int32(clamping: $0) } ?? -1, &found)))
        return PngImage(png: Data(found.png), size: Size(found.size))
    }

    public func pressButton(_ id: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.pressButton(running, profileName, Int32(clamping: id))))
    }

    public func activateCommand(_ id: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.activateCommand(running, profileName, Int32(clamping: id))))
    }

    public func pressKey(_ key: Int, modifiers: Int, text: String?) throws(EngineRefusal) -> KeyPressResult {
        guard let running = control?.running else { throw stopped }
        var result: Int32 = 0
        try EngineRefusal.check(String(mudlet_bridge.pressKey(running, profileName, Int32(clamping: key),
                                                              Int32(clamping: modifiers), text != nil,
                                                              std.string(text ?? ""), &result)))
        // IEngine::KeyPress's order
        switch result {
        case 0: return .bindingRan
        case 1: return .commandRan
        case 3: return .keyKept
        default: return .noBinding
        }
    }

    public func mapPointer(_ event: PointerEvent) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.mapPointer(running, profileName, mudlet_bridge.PointerEvent(event))))
    }

    public func setMapViewOnly(_ viewOnly: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.setMapViewOnly(running, profileName, viewOnly)))
    }

    public func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        if putOff("mapper", { try? $0.setMapScale(scale, density: density) }) { return }
        try EngineRefusal.check(String(mudlet_bridge.setMapScale(running, profileName, scale, density)))
    }

    public func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        if putOff("map", { try? $0.setAppMapSize(size, scale: scale) }) { return }
        var given = mudlet_bridge.Size()
        given.width = Int32(clamping: size.width)
        given.height = Int32(clamping: size.height)
        try EngineRefusal.check(String(mudlet_bridge.setAppMapSize(running, profileName, given, scale)))
    }

    public func appMapPointer(_ event: PointerEvent) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.appMapPointer(running, profileName,
                                                                   mudlet_bridge.PointerEvent(event))))
    }

    public func findRooms(_ text: String) throws(EngineRefusal) -> RoomList {
        guard let running = control?.running else { throw stopped }
        var found = mudlet_bridge.RoomList()
        try EngineRefusal.check(String(mudlet_bridge.findRooms(running, profileName, std.string(text), &found)))
        return RoomList(rooms: found.rooms.map(RoomMatch.init), more: found.more)
    }

    public func showRoom(_ map: MapTarget, room: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.showRoom(running, profileName, map.bridged, Int32(clamping: room))))
    }

    public func moveMap(_ map: MapTarget, pan: Point, zoom: Double, about: Point, seq: Int64) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.moveMap(running, profileName, map.bridged, mudlet_bridge.Point(pan),
                                                             zoom, mudlet_bridge.Point(about), seq)))
    }

    public func followPlayer(_ map: MapTarget) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.followPlayer(running, profileName, map.bridged)))
    }

    public func showMapLevel(_ map: MapTarget, level: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.showMapLevel(running, profileName, map.bridged,
                                                                  Int32(clamping: level))))
    }

    public func showMapArea(_ map: MapTarget, area: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.showMapArea(running, profileName, map.bridged,
                                                                 Int32(clamping: area))))
    }

    public func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails {
        guard let running = control?.running else { throw stopped }
        var details = mudlet_bridge.RoomDetails()
        try EngineRefusal.check(String(mudlet_bridge.roomInfo(running, profileName, Int32(clamping: room), &details)))
        return RoomDetails(details)
    }

    public func walkToRoom(_ room: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.walkToRoom(running, profileName, Int32(clamping: room))))
    }

    public func mapAreas() throws(EngineRefusal) -> [MapAreaInfo] {
        guard let running = control?.running else { throw stopped }
        var areas = mudlet_bridge.MapAreas()
        try EngineRefusal.check(String(mudlet_bridge.mapAreas(running, profileName, &areas)))
        return areas.map { MapAreaInfo(id: Int($0.id), name: String($0.name)) }
    }

    public func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails {
        guard let running = control?.running else { throw stopped }
        var details = mudlet_bridge.RoomDetails()
        try EngineRefusal.check(String(mudlet_bridge.editRoom(running, profileName, Int32(clamping: room),
                                                              mudlet_bridge.RoomEdit(edit), &details)))
        return RoomDetails(details)
    }

    public func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails {
        guard let running = control?.running else { throw stopped }
        var details = mudlet_bridge.RoomDetails()
        try EngineRefusal.check(String(mudlet_bridge.setRoomExit(running, profileName, Int32(clamping: room),
                                                                 std.string(direction), Int32(clamping: to), bothWays,
                                                                 &details)))
        return RoomDetails(details)
    }

    public func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails {
        guard let running = control?.running else { throw stopped }
        var details = mudlet_bridge.RoomDetails()
        try EngineRefusal.check(String(mudlet_bridge.lockRoomExit(running, profileName, Int32(clamping: room),
                                                                  std.string(direction), locked, &details)))
        return RoomDetails(details)
    }

    public func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails {
        guard let running = control?.running else { throw stopped }
        var details = mudlet_bridge.RoomDetails()
        try EngineRefusal.check(String(mudlet_bridge.addRoom(running, profileName, Int32(clamping: beside),
                                                             std.string(direction), &details)))
        return RoomDetails(details)
    }

    public func deleteRoom(_ room: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.deleteRoom(running, profileName, Int32(clamping: room))))
    }

    public func setPlayerRoom(_ room: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.setPlayerRoom(running, profileName, Int32(clamping: room))))
    }

    public func renameArea(_ area: Int, name: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.renameArea(running, profileName, Int32(clamping: area),
                                                                std.string(name))))
    }

    public func mapEnvs() throws(EngineRefusal) -> [MapEnvInfo] {
        guard let running = control?.running else { throw stopped }
        var envs = mudlet_bridge.MapEnvs()
        try EngineRefusal.check(String(mudlet_bridge.mapEnvs(running, profileName, &envs)))
        return envs.map { MapEnvInfo(env: Int($0.env), color: String($0.color)) }
    }

    public func downloadMap() throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.downloadMap(running, profileName)))
    }

    public func cancelMapDownload() throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.cancelMapDownload(running, profileName)))
    }

    public func answerSecureOffer(_ accept: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.answerSecureOffer(running, profileName, accept)))
    }

    public func setScriptsStopped(_ stopped: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw self.stopped }
        try EngineRefusal.check(String(mudlet_bridge.setScriptsStopped(running, profileName, stopped)))
    }

    public func setTimeStamps(_ shown: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.setTimeStamps(running, profileName, shown)))
    }

    public func setReplayRecording(_ record: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.setReplayRecording(running, profileName, record)))
    }

    public func playReplay(_ path: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.playReplay(running, profileName, std.string(path))))
    }

    public func setReplayPaused(_ paused: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.setReplayPaused(running, profileName, paused)))
    }

    public func stopReplay() throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.stopReplay(running, profileName)))
    }

    public func changeReplaySpeed(faster: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.changeReplaySpeed(running, profileName, faster)))
    }

    public func dropOnMainConsole(paths: [String], text: String, x: Int, y: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        var dropped = mudlet_bridge.Strings()
        for path in paths {
            dropped.push_back(std.string(path))
        }
        try EngineRefusal.check(String(mudlet_bridge.dropOnMainConsole(running, profileName, dropped, std.string(text),
                                                                       Int32(clamping: x), Int32(clamping: y))))
    }

    public func loadMapFile(
        _ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void
    ) throws(EngineRefusal) {
        guard let control, let running = control.running else { throw stopped }
        mudlet_bridge.loadMapFile(running, keepMapFile(control, answered), profileName, std.string(path))
    }

    public func saveMapFile(
        _ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void
    ) throws(EngineRefusal) {
        guard let control, let running = control.running else { throw stopped }
        mudlet_bridge.saveMapFile(running, keepMapFile(control, answered), profileName, std.string(path))
    }

    public func cancelMapFile() {
        guard let running = control?.running, let mapFile else { return }
        mudlet_bridge.cancelMapFile(running, mapFile)
    }

    /// A size of this profile's, put off while the engine has a map file (LiveEngineControl.putOff)
    private func putOff(_ what: String, _ call: @escaping @MainActor (LiveEngine) -> Void) -> Bool {
        control?.putOff(what + " " + String(profileName)) { [weak self] in self.map(call) } ?? false
    }

    private func keepMapFile(
        _ control: LiveEngineControl, _ answered: @escaping @MainActor (EngineRefusal?) -> Void
    ) -> Int64 {
        let id = control.keepMapFile { [weak self] refusal in
            self?.mapFile = nil
            answered(refusal)
        }
        mapFile = id
        return id
    }

    public func deleteMap() throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.deleteMap(running, profileName)))
    }

    public func proxy() throws(EngineRefusal) -> Proxy {
        guard let running = control?.running else { throw stopped }
        var found = mudlet_bridge.Proxy()
        try EngineRefusal.check(String(mudlet_bridge.proxy(running, profileName, &found)))
        return Proxy(use: found.use, host: String(found.host), port: Int(found.port), user: String(found.user))
    }

    public func setProxy(_ proxy: Proxy) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        var given = mudlet_bridge.Proxy()
        given.use = proxy.use
        given.host = std.string(proxy.host)
        given.port = Int32(clamping: proxy.port)
        given.user = std.string(proxy.user)
        try EngineRefusal.check(String(mudlet_bridge.setProxy(running, profileName, given)))
    }

    public func settings(_ keys: [String]) throws(EngineRefusal) -> [String: Variant] {
        guard let running = control?.running else { throw stopped }
        var asked = mudlet_bridge.Strings()
        for key in keys {
            asked.push_back(std.string(key))
        }
        var values = mudlet_bridge.VariantMap()
        try EngineRefusal.check(String(mudlet_bridge.settings(running, profileName, asked, &values)))
        return Variant.map(of: values)
    }

    public func setSettings(_ values: [String: Variant]) throws(EngineRefusal) -> [String: String] {
        guard let running = control?.running else { throw stopped }
        var refused = mudlet_bridge.RefusedList()
        try EngineRefusal.check(String(mudlet_bridge.setSettings(running, profileName, Variant.nodes(of: values),
                                                                 &refused)))
        return Dictionary(refused.map { (String($0.key), String($0.reason)) }, uniquingKeysWith: { $1 })
    }

    public func scriptItems(_ kind: ScriptItemKind) throws(EngineRefusal) -> [ScriptItemInfo] {
        guard let running = control?.running else { throw stopped }
        var items = mudlet_bridge.ScriptItems()
        try EngineRefusal.check(String(mudlet_bridge.scriptItems(running, profileName, kind.bridged, &items)))
        return items.map {
            ScriptItemInfo(id: Int($0.id), parent: Int($0.parent), name: String($0.name), folder: $0.folder,
                           enabled: $0.enabled, active: $0.active, package: String($0.package), error: String($0.error),
                           summary: String($0.summary))
        }
    }

    public func scriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) -> [String: Variant] {
        guard let running = control?.running else { throw stopped }
        var fields = mudlet_bridge.VariantMap()
        try EngineRefusal.check(String(mudlet_bridge.scriptItem(running, profileName, kind.bridged,
                                                                Int32(clamping: item), &fields)))
        return Variant.map(of: fields)
    }

    public func addScriptItem(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int {
        guard let running = control?.running else { throw stopped }
        var id: Int32 = 0
        try EngineRefusal.check(String(mudlet_bridge.addScriptItem(running, profileName, kind.bridged,
                                                                   Int32(clamping: parent), Int32(clamping: position),
                                                                   folder, std.string(name), &id)))
        return Int(id)
    }

    public func editScriptItem(_ kind: ScriptItemKind, item: Int, fields: [String: Variant]) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.editScriptItem(running, profileName, kind.bridged,
                                                                    Int32(clamping: item), Variant.nodes(of: fields))))
    }

    public func enableScriptItem(_ kind: ScriptItemKind, item: Int, enabled: Bool) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.enableScriptItem(running, profileName, kind.bridged,
                                                                      Int32(clamping: item), enabled)))
    }

    public func moveScriptItem(_ kind: ScriptItemKind, item: Int, parent: Int, position: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.moveScriptItem(running, profileName, kind.bridged,
                                                                    Int32(clamping: item), Int32(clamping: parent),
                                                                    Int32(clamping: position))))
    }

    public func deleteScriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.deleteScriptItem(running, profileName, kind.bridged,
                                                                      Int32(clamping: item))))
    }

    public func searchScriptItems(_ text: String, caseSensitive: Bool, wholeWord: Bool, limit: Int) throws(EngineRefusal) -> ScriptSearch {
        guard let running = control?.running else { throw stopped }
        var found = mudlet_bridge.ScriptSearch()
        try EngineRefusal.check(String(mudlet_bridge.searchScriptItems(running, profileName, std.string(text),
                                                                       caseSensitive, wholeWord, Int32(clamping: limit),
                                                                       &found)))
        return ScriptSearch(matches: found.matches.map {
            ScriptSearchMatch(kind: ScriptItemKind(bridged: $0.kind), item: Int($0.item), name: String($0.name),
                              field: ScriptSearchField(bridged: $0.field), index: Int($0.index), text: String($0.text),
                              start: Int($0.start))
        }, more: found.more)
    }

    public func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables {
        guard let running = control?.running else { throw stopped }
        var keys = mudlet_bridge.VariablePath()
        for key in path {
            var given = mudlet_bridge.VariableKey()
            given.name = std.string(key.name)
            given.type = key.type.bridged
            keys.push_back(given)
        }
        var listed = mudlet_bridge.Variables()
        try EngineRefusal.check(String(mudlet_bridge.variables(running, profileName, keys, showHidden, &listed)))
        return Variables(variables: listed.variables.map {
            Variable(key: VariableKey(name: String($0.key.name), type: VariableType(bridged: $0.key.type)),
                     type: VariableType(bridged: $0.type), value: String($0.value), hidden: $0.hidden,
                     members: Int($0.members), membersIndexed: $0.membersIndexed)
        }, hiddenLeftOut: Int(listed.hiddenLeftOut))
    }

    public func packages() throws(EngineRefusal) -> [PackageInfo] {
        guard let running = control?.running else { throw stopped }
        var listed = mudlet_bridge.Packages()
        try EngineRefusal.check(String(mudlet_bridge.packages(running, profileName, &listed)))
        return listed.map {
            PackageInfo(name: String($0.name), title: String($0.title), author: String($0.author),
                        version: String($0.version), description: String($0.description), icon: String($0.icon),
                        mobile: $0.mobile)
        }
    }

    public func installPackage(_ path: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.installPackage(running, profileName, std.string(path))))
    }

    public func uninstallPackage(_ name: String) throws(EngineRefusal) {
        guard let running = control?.running else { throw stopped }
        try EngineRefusal.check(String(mudlet_bridge.uninstallPackage(running, profileName, std.string(name))))
    }

    public func checkLua(_ code: String) -> LuaProblem? {
        guard let running = control?.running else { return nil }
        var problem = mudlet_bridge.LuaProblem()
        guard mudlet_bridge.checkLua(running, profileName, std.string(code), &problem) else { return nil }
        return LuaProblem(line: Int(problem.line), message: String(problem.message))
    }

    public func errorConsole() -> [ErrorConsoleEntry] {
        guard let running = control?.running else { return [] }
        return mudlet_bridge.errorConsole(running, profileName).map(ErrorConsoleEntry.init)
    }

    public func clearErrorConsole() {
        guard let running = control?.running else { return }
        _ = mudlet_bridge.clearErrorConsole(running, profileName)
    }
}

// IEngine's orders of ScriptItemKind, ScriptSearchField and VariableType, which MudletCore's keep
extension ScriptItemKind {
    var bridged: Int32 {
        Int32(Self.allCases.firstIndex(of: self)!)
    }

    init(bridged: Int32) {
        self = Self.allCases.indices.contains(Int(bridged)) ? Self.allCases[Int(bridged)] : .trigger
    }
}

extension ScriptSearchField {
    private static let order: [Self] = [.name, .command, .commandDown, .commandUp, .pattern, .event, .css, .lua]

    init(bridged: Int32) {
        self = Self.order.indices.contains(Int(bridged)) ? Self.order[Int(bridged)] : .name
    }
}

extension VariableType {
    private static let order: [Self] = [.other, .boolean, .number, .string, .table, .function]

    var bridged: Int32 {
        Int32(Self.order.firstIndex(of: self)!)
    }

    init(bridged: Int32) {
        self = Self.order.indices.contains(Int(bridged)) ? Self.order[Int(bridged)] : .other
    }
}

extension ErrorConsoleEntry {
    init(_ entry: mudlet_bridge.ErrorConsoleEntry) {
        self.init(n: entry.n, at: entry.at, debug: entry.debug, object: String(entry.object),
                  function: String(entry.function), event: String(entry.event), message: String(entry.message),
                  kind: String(entry.kind), item: Int(entry.item), line: Int(entry.line))
    }
}

/// The bridge's flattened QVariantMap: each list's or map's members follow it, with its index as parent
extension Variant {
    static func map(of nodes: mudlet_bridge.VariantMap) -> [String: Variant] {
        let flat = Array(nodes)
        var members = [Int32: [Int]]()
        for index in flat.indices where flat[index].parent >= -1 && flat[index].parent < Int32(index) {
            members[flat[index].parent, default: []].append(index)
        }
        func value(_ index: Int) -> Variant {
            let node = flat[index]
            switch node.kind {
            case .boolean: return .bool(node.boolean)
            case .integer: return .int(Int(truncatingIfNeeded: node.integer))
            case .real: return .double(node.real)
            case .list: return .list((members[Int32(index)] ?? []).map(value))
            case .map: return .map(map(Int32(index)))
            default: return .string(String(node.string))
            }
        }
        func map(_ parent: Int32) -> [String: Variant] {
            Dictionary((members[parent] ?? []).map { (String(flat[$0].key), value($0)) }, uniquingKeysWith: { $1 })
        }
        return map(-1)
    }

    static func nodes(of map: [String: Variant]) -> mudlet_bridge.VariantMap {
        var nodes = mudlet_bridge.VariantMap()
        func add(_ value: Variant, key: String, parent: Int32) {
            var node = mudlet_bridge.VariantNode()
            node.key = std.string(key)
            node.parent = parent
            switch value {
            case let .bool(flag):
                node.kind = .boolean
                node.boolean = flag
            case let .int(number):
                node.kind = .integer
                node.integer = Int64(number)
            case let .double(number):
                node.kind = .real
                node.real = number
            case let .string(text):
                node.kind = .string
                node.string = std.string(text)
            case .list:
                node.kind = .list
            case .map:
                node.kind = .map
            }
            nodes.push_back(node)
            let index = Int32(nodes.size() - 1)
            switch value {
            case let .list(members):
                for member in members {
                    add(member, key: "", parent: index)
                }
            case let .map(members):
                for (name, member) in members {
                    add(member, key: name, parent: index)
                }
            default:
                break
            }
        }
        for (key, value) in map {
            add(value, key: key, parent: -1)
        }
        return nodes
    }
}

extension MapTarget {
    /// IEngine::MapTarget's order
    var bridged: Int32 {
        switch self {
        case .mapper: 0
        case .app: 1
        }
    }
}
