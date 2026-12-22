import Foundation
import MudletCore

/// What a FakeEngine does with its FakeMap: the app's own map (IEngine.setAppMapSize, IFrontend.appMap), drawn as a
/// PNG of squares and lines with the MapViewInfo Mudlet would give it, moved, zoomed and centred as asked, and the
/// rooms' queries and edits, the map the game offers and its download, and map files loaded and saved; and the
/// mapper window's map (IEngine.setMapScale, IFrontend.map), a view of its own, drawn while showMapper places one.
@MainActor
public final class FakeMapSession {
    public var map: FakeMap
    /// Where IEngine.walkToRoom walked to, in order
    public private(set) var walks: [Int] = []
    /// Whether the map is only viewed, not edited (IEngine.setMapViewOnly)
    public private(set) var viewOnly = true

    /// Rooms across the frame's narrow side, as Mudlet's map starts and keeps it
    nonisolated public static let startZoom = 9.0
    public static let minZoom = 3.0
    public static let maxZoom = 30.0

    var frontend: () -> (any IFrontend)? = { nil }

    // What one of the two maps shows: its size, which none draws, the scale its PNG is drawn at, and where it looks
    private struct View {
        var size = Size.zero
        var scale = 1.0
        var area = 0
        var level = 0
        var centre = (x: 0.0, y: 0.0)
        var zoom = FakeMapSession.startZoom
        var following = true
        var moved: Int64 = 0

        var roomSize: Double { Double(min(size.width, size.height)) / zoom }
    }

    private var views: [MapTarget: View] = [.app: View(), .mapper: View()]

    public init(map: FakeMap = .demo) {
        self.map = map
        followPlayerNow(.app)
        followPlayerNow(.mapper)
    }

    // MARK: The view

    func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal) {
        guard scale >= 1, scale <= EngineLimits.maxAppMapScale else { throw EngineRefusal("scale out of range") }
        let stopping = size.isEmpty && drawn(.app)
        views[.app]?.size = size.isEmpty ? .zero : size
        views[.app]?.scale = scale
        if stopping {
            frontend()?.appMap(nil)
        } else {
            draw()
        }
    }

    /// A script's mapper window placed at size, in its pixels, as Mudlet shows one; none hides it, which sends no more
    /// of its map
    public func showMapper(_ size: Size?) {
        let hiding = size == nil && drawn(.mapper)
        views[.mapper]?.size = size ?? .zero
        if hiding {
            frontend()?.map(nil)
        } else {
            draw()
        }
    }

    func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal) {
        guard scale >= 1, scale <= EngineLimits.maxMapScale, density >= 1, density <= EngineLimits.maxAppMapScale else {
            throw EngineRefusal("scale out of range")
        }
        views[.mapper]?.scale = scale
        draw()
    }

    func moveMap(_ target: MapTarget, pan: Point, zoom by: Double, about: Point, seq: Int64) throws(EngineRefusal) {
        guard var view = views[target], !view.size.isEmpty else { throw EngineRefusal("no map is drawn") }
        guard by > 0, by.isFinite, pan.x.isFinite, pan.y.isFinite else { throw EngineRefusal("not a move") }
        var cell = view.roomSize
        view.centre.x -= pan.x / cell
        view.centre.y += pan.y / cell
        let mx = view.centre.x + (about.x - Double(view.size.width) / 2) / cell
        let my = view.centre.y - (about.y - Double(view.size.height) / 2) / cell
        view.zoom = min(max(view.zoom / by, Self.minZoom), Self.maxZoom)
        cell = view.roomSize
        view.centre.x = mx - (about.x - Double(view.size.width) / 2) / cell
        view.centre.y = my + (about.y - Double(view.size.height) / 2) / cell
        if let here = map.rooms[map.player] {
            view.following = view.following && abs(view.centre.x - Double(here.x)) < 1e-9
                && abs(view.centre.y - Double(here.y)) < 1e-9
        }
        view.moved = seq
        views[target] = view
        draw()
    }

    func followPlayer(_ target: MapTarget) throws(EngineRefusal) {
        followPlayerNow(target)
        draw()
    }

    func showRoom(_ target: MapTarget, room: Int) throws(EngineRefusal) {
        guard let shown = map.rooms[room] else { throw EngineRefusal("no room \(room)") }
        views[target]?.area = shown.area
        views[target]?.level = shown.z
        views[target]?.centre = (Double(shown.x), Double(shown.y))
        views[target]?.following = room == map.player
        draw()
    }

    func showMapLevel(_ target: MapTarget, level: Int) throws(EngineRefusal) {
        guard let area = views[target]?.area, levels(of: area).contains(level) else {
            throw EngineRefusal("no level \(level)")
        }
        views[target]?.level = level
        views[target]?.following = false
        draw()
    }

    func showMapArea(_ target: MapTarget, area: Int) throws(EngineRefusal) {
        guard let first = map.rooms.values.filter({ $0.area == area }).min(by: { $0.id < $1.id }) else {
            throw EngineRefusal("no area \(area)")
        }
        views[target]?.area = area
        views[target]?.level = first.z
        views[target]?.centre = (Double(first.x), Double(first.y))
        views[target]?.following = false
        draw()
    }

    /// A press, release or move on that map does nothing here; a double-click on a room walks there, as on the desktop,
    /// and one on a room with no way there is no refusal
    func pointer(_ target: MapTarget, event: PointerEvent) throws(EngineRefusal) {
        guard let frame = frame(target), let view = frame.view else { throw EngineRefusal("no map is drawn") }
        guard event.kind == .doubleClick else { return }
        let half = view.roomSize / 2
        guard
            let room = view.rooms.first(where: {
                abs($0.position.x - event.position.x) <= half && abs($0.position.y - event.position.y) <= half
            }), room.id != map.player, map.path(to: room.id) != nil
        else { return }
        try walkToRoom(room.id)
    }

    func setMapViewOnly(_ viewOnly: Bool) {
        self.viewOnly = viewOnly
        draw()
    }

    // MARK: Rooms

    func findRooms(_ text: String) -> RoomList { map.find(text) }

    func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails {
        guard let details = map.details(room) else { throw EngineRefusal("no room \(room)") }
        return details
    }

    func walkToRoom(_ room: Int) throws(EngineRefusal) {
        guard map.rooms[room] != nil else { throw EngineRefusal("no room \(room)") }
        guard room != map.player else { throw EngineRefusal("you are already there") }
        guard map.path(to: room) != nil else { throw EngineRefusal("no path to room \(room)") }
        walks.append(room)
        map.player = room
        playerMoved()
        draw()
    }

    func mapAreas() -> [MapAreaInfo] { map.areaList }

    func mapEnvs() -> [MapEnvInfo] { map.envs }

    func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails {
        try editing()
        guard var changed = map.rooms[room] else { throw EngineRefusal("no room \(room)") }
        if let name = edit.name { changed.name = name }
        if let symbol = edit.symbol { changed.symbol = symbol }
        if let env = edit.env { changed.env = env }
        if let weight = edit.weight {
            guard weight >= 1 else { throw EngineRefusal("a weight is at least 1") }
            changed.weight = weight
        }
        if let locked = edit.locked { changed.locked = locked }
        if let position = edit.position {
            changed.x = position.x
            changed.y = position.y
            changed.z = position.z
        }
        map.rooms[room] = changed
        draw()
        return try roomInfo(room)
    }

    func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails {
        try editing()
        guard map.rooms[room] != nil else { throw EngineRefusal("no room \(room)") }
        guard let back = FakeMap.reverse[direction] else { throw EngineRefusal("no direction \(direction)") }
        if to == 0 {
            if bothWays, let old = map.rooms[room]?.exits[direction], map.rooms[old]?.exits[back] == room {
                map.rooms[old]?.exits[back] = nil
                map.rooms[old]?.lockedExits.remove(back)
            }
            map.rooms[room]?.exits[direction] = nil
            map.rooms[room]?.lockedExits.remove(direction)
        } else {
            guard map.rooms[to] != nil else { throw EngineRefusal("no room \(to)") }
            map.rooms[room]?.exits[direction] = to
            if bothWays { map.rooms[to]?.exits[back] = room }
        }
        draw()
        return try roomInfo(room)
    }

    func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails {
        try editing()
        guard map.rooms[room]?.exits[direction] != nil else { throw EngineRefusal("no exit \(direction) from room \(room)") }
        if locked {
            map.rooms[room]?.lockedExits.insert(direction)
        } else {
            map.rooms[room]?.lockedExits.remove(direction)
        }
        draw()
        return try roomInfo(room)
    }

    func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails {
        try editing()
        guard let from = map.rooms[beside] else { throw EngineRefusal("no room \(beside)") }
        guard let offset = FakeMap.offsets[direction], let back = FakeMap.reverse[direction] else {
            throw EngineRefusal("the fake engine places no room \(direction)")
        }
        guard from.exits[direction] == nil else { throw EngineRefusal("an exit already goes \(direction)") }
        let id = (map.rooms.keys.max() ?? 0) + 1
        map.rooms[id] = FakeRoom(id: id, name: "", area: from.area, x: from.x + offset.0, y: from.y + offset.1, z: from.z + offset.2, exits: [back: beside])
        map.rooms[beside]?.exits[direction] = id
        draw()
        return try roomInfo(id)
    }

    func deleteRoom(_ room: Int) throws(EngineRefusal) {
        try editing()
        guard map.rooms[room] != nil else { throw EngineRefusal("no room \(room)") }
        guard room != map.player else { throw EngineRefusal("the player is in room \(room)") }
        map.rooms[room] = nil
        for (id, other) in map.rooms {
            for (direction, to) in other.exits where to == room {
                map.rooms[id]?.exits[direction] = nil
                map.rooms[id]?.lockedExits.remove(direction)
            }
        }
        draw()
    }

    func setPlayerRoom(_ room: Int) throws(EngineRefusal) {
        guard map.rooms[room] != nil else { throw EngineRefusal("no room \(room)") }
        map.player = room
        playerMoved()
        draw()
    }

    func renameArea(_ area: Int, name: String) throws(EngineRefusal) {
        try editing()
        guard map.areas[area] != nil else { throw EngineRefusal("no area \(area)") }
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw EngineRefusal("an area needs a name") }
        map.areas[area] = name
        draw()
    }

    // MARK: The offered map and map files

    /// The map the game offers and its download, as IFrontend.mapDownload last said it
    public private(set) var download = MapDownload()
    /// The paths loadMapFile loaded, and saveMapFile saved to, in order
    public private(set) var loadedFiles: [String] = []
    public private(set) var savedFiles: [String] = []
    /// How many steps a JSON map file's progress goes through, each a chance to stop it; an XML or binary map shows none
    public var fileSteps = 3
    /// Whether a map file stops after its first progress until releaseFile(), as the live engine's goes on after the call
    public var holdsFiles = false
    private var heldFile: (@MainActor () -> Void)?
    private var waiting: [(key: String, call: @MainActor () -> Void)] = []
    private var fileCancelAsked = false
    /// Given each IFrontend.mapDownload and mapFile as the frontend is, for a test to hand them on as the app's session
    /// hands them to its map, from inside the engine's call
    public var downloadHeard: (@MainActor (MapDownload) -> Void)?
    public var fileHeard: (@MainActor (MapFile) -> Void)?

    /// The game offers its map from host (GMCP's Client.Map), or no longer does with none
    public func offer(host: String?) {
        tell(MapDownload(offered: host != nil, host: host ?? ""))
    }

    /// The download goes on: value bytes of maximum have come; cancelable false once it has all come and loads
    public func downloadProgress(value: Int, maximum: Int = 4_000_000, cancelable: Bool = true) {
        var next = download
        next.state = .downloading
        next.value = value
        next.maximum = maximum
        next.cancelable = cancelable
        tell(next)
    }

    /// The download ends: loaded, the map replaced by loaded and drawn, or failed for error
    public func endDownload(loaded: FakeMap?, error: String = "") {
        var next = download
        next.state = loaded == nil ? .failed : .loaded
        next.label = ""
        next.cancelable = false
        next.error = loaded == nil ? error : ""
        if let loaded { map = loaded }
        tell(next)
        if loaded != nil { draw() }
    }

    func downloadMap() throws(EngineRefusal) {
        guard download.offered else { throw EngineRefusal("the game offers no map") }
        guard download.state != .downloading else { throw EngineRefusal("the map is already downloading") }
        tell(MapDownload(offered: true, host: download.host, state: .downloading, cancelable: true))
    }

    func cancelMapDownload() throws(EngineRefusal) {
        guard download.state == .downloading, download.cancelable else { throw EngineRefusal("no download can be stopped") }
        var next = download
        next.state = .cancelled
        next.cancelable = false
        tell(next)
    }

    func loadMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) {
        guard let data = FileManager.default.contents(atPath: path) else {
            answered(EngineRefusal("no file at \(path)"))
            return
        }
        file(.load, path: path, answered: answered) { [self] in
            guard !data.isEmpty else {
                tellFile(MapFile(operation: .load, state: .failed, error: "the file is empty"))
                return
            }
            loadedFiles.append(path)
            tellFile(MapFile(operation: .load, state: .done))
            draw()
        }
    }

    func saveMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) {
        guard !map.rooms.isEmpty else {
            answered(EngineRefusal("the map has no rooms"))
            return
        }
        file(.save, path: path, answered: answered) { [self] in
            guard FileManager.default.createFile(atPath: path, contents: Data("fake map: \(map.rooms.count) rooms".utf8))
            else {
                tellFile(MapFile(operation: .save, state: .failed, error: "could not write \(path)"))
                return
            }
            savedFiles.append(path)
            tellFile(MapFile(operation: .save, state: .done))
        }
    }

    func cancelMapFile() { fileCancelAsked = true }

    /// Goes on with the map file held (holdsFiles) to its end
    public func releaseFile() {
        let go = heldFile
        heldFile = nil
        go?()
        while heldFile == nil, !waiting.isEmpty { waiting.removeFirst().call() }
    }

    var hasFile: Bool { heldFile != nil }

    /// As IEngine.whenFree, while a file is held
    func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void) {
        waiting.removeAll { $0.key == key }
        guard hasFile else { return call() }
        waiting.append((key, call))
    }

    // The file's first progress, then the rest of it and its answer, at once or once released
    private func file(
        _ operation: MapFile.Operation, path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void,
        done: @escaping @MainActor () -> Void
    ) {
        fileCancelAsked = false
        let steps = path.lowercased().hasSuffix(".json") ? fileSteps : 0
        func goOn(from step: Int) {
            for step in step..<max(step, steps) {
                tellFile(MapFile(operation: operation, label: "Rooms", value: step, maximum: steps, cancelable: true))
                if fileCancelAsked {
                    tellFile(MapFile(operation: operation, state: .cancelled))
                    answered(nil)
                    return
                }
            }
            done()
            answered(nil)
        }
        guard holdsFiles else {
            goOn(from: 0)
            return
        }
        tellFile(MapFile(operation: operation, label: "Rooms", value: 0, maximum: steps, cancelable: steps > 0))
        heldFile = { goOn(from: 1) }
    }

    private func tell(_ next: MapDownload) {
        download = next
        frontend()?.mapDownload(next)
        downloadHeard?(next)
    }

    private func tellFile(_ file: MapFile) {
        frontend()?.mapFile(file)
        fileHeard?(file)
    }

    // MARK: Drawing

    private func editing() throws(EngineRefusal) {
        if viewOnly { throw EngineRefusal("the map is not being edited") }
    }

    private func followPlayerNow(_ target: MapTarget) {
        guard let here = map.rooms[map.player] else { return }
        views[target]?.area = here.area
        views[target]?.level = here.z
        views[target]?.centre = (Double(here.x), Double(here.y))
        views[target]?.following = true
    }

    // Both maps follow the player to another room, one panned away from it too
    private func playerMoved() {
        followPlayerNow(.app)
        followPlayerNow(.mapper)
    }

    private func levels(of area: Int) -> [Int] {
        Set(map.rooms.values.filter { $0.area == area }.map(\.z)).sorted()
    }

    /// The frame of that map as the engine would send it now, nil while none is asked for or the map has no rooms
    public func frame(_ target: MapTarget = .app) -> MapFrame? {
        guard let view = views[target], !view.size.isEmpty, !map.rooms.isEmpty else { return nil }
        let size = view.size
        let centre = view.centre
        let area = view.area
        let level = view.level
        let cell = view.roomSize
        func place(_ room: FakeRoom) -> Point {
            Point(x: Double(size.width) / 2 + (Double(room.x) - centre.x) * cell, y: Double(size.height) / 2 - (Double(room.y) - centre.y) * cell)
        }
        let shown = map.rooms.values.filter { $0.area == area && $0.z == level }.sorted { $0.id < $1.id }
        let places = shown.map { MapRoomPlace(id: $0.id, position: place($0), name: $0.name) }.filter {
            $0.position.x >= -cell && $0.position.y >= -cell && $0.position.x <= Double(size.width) + cell && $0.position.y <= Double(size.height) + cell
        }
        let info = MapViewInfo(
            area: area, areaName: map.areas[area] ?? "", level: level, zoom: view.zoom, minZoom: Self.minZoom,
            maxZoom: Self.maxZoom, following: view.following, playerRoom: map.player, roomSize: cell, moved: view.moved,
            rooms: places, levels: levels(of: area)
        )
        var box = MapInfo()
        if let here = map.rooms[map.player] {
            box = MapInfo(lines: [MapInfoLine(text: "\(here.name) (\(here.id)) in \(map.areas[here.area] ?? "")", bold: true, italic: false, color: "#ffffff")], background: "#000000", backgroundAlpha: 200)
        }
        let png = png(shown: shown, place: place, cell: cell, view: view)
        return MapFrame(png: png, size: size, viewOnly: viewOnly, view: info, info: box)
    }

    private func draw() {
        if drawn(.app) { frontend()?.appMap(frame(.app)) }
        if drawn(.mapper) { frontend()?.map(frame(.mapper)) }
    }

    private func drawn(_ target: MapTarget) -> Bool { !(views[target]?.size.isEmpty ?? true) }

    private func png(shown: [FakeRoom], place: (FakeRoom) -> Point, cell: Double, view: View) -> Data {
        let size = view.size
        let scale = view.scale
        let area = view.area
        let level = view.level
        var canvas = FakeCanvas(width: Int((Double(size.width) * scale).rounded()), height: Int((Double(size.height) * scale).rounded()))
        for room in shown {
            let from = place(room)
            for (direction, to) in room.exits {
                guard FakeMap.offsets[direction] != nil, let there = map.rooms[to], there.area == area, there.z == level else { continue }
                let end = place(there)
                canvas.line(from.x * scale, from.y * scale, end.x * scale, end.y * scale, color: 0xB4B4B4)
            }
        }
        let side = cell * 0.6 * scale
        for room in shown {
            let at = place(room)
            let color = map.envs.first { $0.env == room.env }.flatMap { UInt32($0.color.dropFirst(), radix: 16) } ?? 0x32A050
            canvas.fill(at.x * scale - side / 2, at.y * scale - side / 2, side, side, color: color)
            if room.id == map.player {
                canvas.frame(at.x * scale - side / 2, at.y * scale - side / 2, side, side, color: 0xFF3030)
            }
        }
        return canvas.png()
    }
}

/// An RGB picture drawn with squares and lines, written as a PNG
struct FakeCanvas {
    let width: Int
    let height: Int
    private var pixels: [UInt8]

    init(width: Int, height: Int) {
        self.width = max(width, 1)
        self.height = max(height, 1)
        pixels = [UInt8](repeating: 0, count: self.width * self.height * 3)
    }

    mutating func set(_ x: Int, _ y: Int, _ color: UInt32) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let i = (y * width + x) * 3
        pixels[i] = UInt8(color >> 16 & 0xFF)
        pixels[i + 1] = UInt8(color >> 8 & 0xFF)
        pixels[i + 2] = UInt8(color & 0xFF)
    }

    mutating func fill(_ x: Double, _ y: Double, _ w: Double, _ h: Double, color: UInt32) {
        let left = max(Int(x.rounded()), 0)
        let top = max(Int(y.rounded()), 0)
        let right = min(Int((x + w).rounded()), width)
        let bottom = min(Int((y + h).rounded()), height)
        guard left < right, top < bottom else { return }
        for py in top..<bottom {
            for px in left..<right { set(px, py, color) }
        }
    }

    mutating func frame(_ x: Double, _ y: Double, _ w: Double, _ h: Double, color: UInt32) {
        let t = max(w / 8, 1)
        fill(x, y, w, t, color: color)
        fill(x, y + h - t, w, t, color: color)
        fill(x, y, t, h, color: color)
        fill(x + w - t, y, t, h, color: color)
    }

    mutating func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, color: UInt32) {
        let steps = Int(max(abs(x1 - x0), abs(y1 - y0)).rounded(.up))
        guard steps > 0 else { return }
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            set(Int((x0 + (x1 - x0) * t).rounded()), Int((y0 + (y1 - y0) * t).rounded()), color)
        }
    }

    /// The picture as a PNG: 8-bit RGB, its zlib stream in stored blocks, as a test reads only its size and pixels
    func png() -> Data {
        var raw = [UInt8]()
        raw.reserveCapacity(height * (width * 3 + 1))
        for y in 0..<height {
            raw.append(0)
            raw.append(contentsOf: pixels[(y * width * 3)..<((y + 1) * width * 3)])
        }
        var zlib: [UInt8] = [0x78, 0x01]
        var at = 0
        repeat {
            let n = min(65535, raw.count - at)
            let last: UInt8 = at + n == raw.count ? 1 : 0
            zlib += [last, UInt8(n & 0xFF), UInt8(n >> 8), UInt8(~n & 0xFF), UInt8((~n >> 8) & 0xFF)]
            zlib += raw[at..<(at + n)]
            at += n
        } while at < raw.count
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in raw {
            a = (a + UInt32(byte)) % 65521
            b = (b + a) % 65521
        }
        zlib += Self.bigEndian(b << 16 | a)

        var out: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        out += Self.chunk("IHDR", Self.bigEndian(UInt32(width)) + Self.bigEndian(UInt32(height)) + [8, 2, 0, 0, 0])
        out += Self.chunk("IDAT", zlib)
        out += Self.chunk("IEND", [])
        return Data(out)
    }

    private static func bigEndian(_ v: UInt32) -> [UInt8] {
        [UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(type.utf8) + data
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in body { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return bigEndian(UInt32(data.count)) + body + bigEndian(~crc)
    }
}
