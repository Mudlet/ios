import Foundation
import MudletCore

/// An engine that installs and removes packages at once, for the package manager's tests: MudletCoreTesting's
/// FakeEngine refuses them. refusing names the calls it refuses, with why; answer is called within installPackage, as
/// the engine may answer it there.
@MainActor
final class PackageEngine: IEngine {
    var installed: [PackageInfo] = []
    var refusing: [String: String] = [:]
    var answer: ((String) -> Void)?
    private(set) var calls: [String] = []
    private(set) var luaRun: [String] = []

    init(installed: [PackageInfo] = []) {
        self.installed = installed
    }

    private func check(_ call: String) throws(EngineRefusal) {
        if let reason = refusing[call] { throw EngineRefusal(reason) }
    }

    func packages() throws(EngineRefusal) -> [PackageInfo] {
        calls.append("packages")
        try check("packages")
        return installed
    }

    func installPackage(_ path: String) throws(EngineRefusal) {
        calls.append("installPackage \(path)")
        try check("installPackage")
        answer?(path)
    }

    func uninstallPackage(_ name: String) throws(EngineRefusal) {
        calls.append("uninstallPackage \(name)")
        try check("uninstallPackage")
        installed.removeAll { $0.name == name }
    }

    func runLua(_ code: String) { luaRun.append(code) }

    func connectTo(host: String, port: Int, tls: Bool?) {}
    func send(_ line: String) {}
    func sendHidden(_ line: String) {}
    func dismissHidden() {}
    func complete(_ text: String, fromHistory: Bool) -> String { "" }
    func history() -> [String] { [] }
    func disconnectFromGame() {}
    func setScreenSize(columns: Int, rows: Int) {}
    func link(window: String, id: Int) throws(EngineRefusal) -> ConsoleLink { throw EngineRefusal("not here") }
    func followLink(window: String, id: Int, item: Int?) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setMainWindowSize(width: Int, height: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setMainWindowDevice(_ device: MainWindowDevice) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func windowText(_ window: String, first: Int, count: Int) -> WindowText? { nil }
    func placeUserWindow(_ name: String, geometry: Rect, floating: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func closeUserWindow(_ name: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func sendWindowCommandLine(_ name: String, text: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setTextBoxText(_ name: String, text: String) throws(EngineRefusal) -> String { throw EngineRefusal("not here") }
    func selectFrameTab(_ name: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func followLabelLink(_ label: String, href: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func pointer(window: String, event: PointerEvent) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func image(path: String, size: Size, frame: Int?) throws(EngineRefusal) -> PngImage { throw EngineRefusal("not here") }
    func pressButton(_ id: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func activateCommand(_ id: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func pressKey(_ key: Int, modifiers: Int, text: String?) throws(EngineRefusal) -> KeyPressResult { throw EngineRefusal("not here") }
    func mapPointer(_ event: PointerEvent) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setMapViewOnly(_ viewOnly: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func appMapPointer(_ event: PointerEvent) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func findRooms(_ text: String) throws(EngineRefusal) -> RoomList { throw EngineRefusal("not here") }
    func showRoom(_ map: MapTarget, room: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func moveMap(_ map: MapTarget, pan: Point, zoom: Double, about: Point, seq: Int64) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func followPlayer(_ map: MapTarget) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func showMapLevel(_ map: MapTarget, level: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func showMapArea(_ map: MapTarget, area: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails { throw EngineRefusal("not here") }
    func walkToRoom(_ room: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func mapAreas() throws(EngineRefusal) -> [MapAreaInfo] { throw EngineRefusal("not here") }
    func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails { throw EngineRefusal("not here") }
    func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails { throw EngineRefusal("not here") }
    func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails { throw EngineRefusal("not here") }
    func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails { throw EngineRefusal("not here") }
    func deleteRoom(_ room: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setPlayerRoom(_ room: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func renameArea(_ area: Int, name: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func mapEnvs() throws(EngineRefusal) -> [MapEnvInfo] { throw EngineRefusal("not here") }
    func downloadMap() throws(EngineRefusal) { throw EngineRefusal("not here") }
    func cancelMapDownload() throws(EngineRefusal) { throw EngineRefusal("not here") }
    func answerSecureOffer(_ accept: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setScriptsStopped(_ stopped: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setTimeStamps(_ shown: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setReplayRecording(_ record: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func playReplay(_ path: String) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func setReplayPaused(_ paused: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func stopReplay() throws(EngineRefusal) { throw EngineRefusal("not here") }
    func changeReplaySpeed(faster: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func dropOnMainConsole(paths: [String], text: String, x: Int, y: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func loadMapFile(_ path: String, cancelAsked: () -> Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func saveMapFile(_ path: String, cancelAsked: () -> Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func deleteMap() throws(EngineRefusal) { throw EngineRefusal("not here") }
    func proxy() throws(EngineRefusal) -> Proxy { throw EngineRefusal("not here") }
    func setProxy(_ proxy: Proxy) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func settings(_ keys: [String]) throws(EngineRefusal) -> [String: Variant] { throw EngineRefusal("not here") }
    func setSettings(_ values: [String: Variant]) throws(EngineRefusal) -> [String: String] { throw EngineRefusal("not here") }
    func scriptItems(_ kind: ScriptItemKind) throws(EngineRefusal) -> [ScriptItemInfo] { throw EngineRefusal("not here") }
    func scriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) -> [String: Variant] { throw EngineRefusal("not here") }
    func addScriptItem(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int { throw EngineRefusal("not here") }
    func editScriptItem(_ kind: ScriptItemKind, item: Int, fields: [String: Variant]) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func enableScriptItem(_ kind: ScriptItemKind, item: Int, enabled: Bool) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func moveScriptItem(_ kind: ScriptItemKind, item: Int, parent: Int, position: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func deleteScriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) { throw EngineRefusal("not here") }
    func searchScriptItems(_ text: String, caseSensitive: Bool, wholeWord: Bool, limit: Int) throws(EngineRefusal) -> ScriptSearch { throw EngineRefusal("not here") }
    func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables { throw EngineRefusal("not here") }
    func checkLua(_ code: String) -> LuaProblem? { nil }
    func errorConsole() -> [ErrorConsoleEntry] { [] }
    func clearErrorConsole() {}
}

/// The repository as a test answers it: answers by address, each request kept in asked; while held, a request waits
/// for release, so that a test sees what is shown while it is under way
@MainActor
final class CaughtFetch: RepositoryFetch {
    var answers: [String: Data] = [:]
    private(set) var asked: [String] = []
    var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func get(_ url: String, timeoutMs: Int, maxBytes: Int64) async throws -> Data {
        asked.append(url)
        if held { await withCheckedContinuation { waiting.append($0) } }
        guard let bytes = answers[url] else { throw RepositoryFetchError("offline") }
        if Int64(bytes.count) > maxBytes { throw RepositoryFetchError("too big") }
        return bytes
    }

    func release() {
        held = false
        let resumed = waiting
        waiting = []
        for request in resumed { request.resume() }
    }
}

/// Reads the kept index as the app does, but while held waits for release first
@MainActor
final class HeldRead {
    var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func read(_ file: URL) async throws -> Data? {
        let data = try await PackageRepository.read(file)
        if held { await withCheckedContinuation { waiting.append($0) } }
        return data
    }

    /// Whether a read has read the file and waits
    var waits: Bool { !waiting.isEmpty }

    func release() {
        held = false
        let resumed = waiting
        waiting = []
        for read in resumed { read.resume() }
    }
}

func temporaryDirectory(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
