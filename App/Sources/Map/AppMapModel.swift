import MudletCore
import Observation
import SwiftUI
import UIKit

/// One of the profile's two maps as the app shows it: the app's own (target .app: IEngine.setAppMapSize,
/// IFrontend.appMap) or the mapper window's (.mapper: IEngine.setMapScale, IFrontend.map). Its last frame and picture,
/// decoded off the main thread, its moves (mover) and rooms (rooms), and why the engine last refused one of its
/// requests, shown until dismissed or the next request goes through, with the map the game offers and its download
/// (download), and the map's files (files). The profile's GameSession, its IFrontend, gives the app's own each frame
/// (onFrame), each mapDownload (download.onMapDownload) and each mapFile (files.onMapFile) as its mapModel; the map's
/// view asks for it at its size (ask).
@MainActor
@Observable
final class AppMapModel {
    let engine: any IEngine
    let target: MapTarget
    /// The mapper window's size in its pixels, which its frames are drawn at, as the game screen places it
    var windowSize = Size.zero
    let mover: MapMover
    let rooms: MapRooms
    let download: MapDownloadState
    let files: MapFileRun
    /// This map's folder in the caches' map-files folder, which its saves empty and no other map's touch
    let filesFolder: URL

    /// The frame shown, and its picture; nil while the engine draws none
    private(set) var frame: MapFrame?
    private(set) var image: UIImage?
    /// The frame's colours, for how strongly it shows behind the text
    private(set) var tones: MapBehindText.Tones?
    /// The frame with its background cut out, and what the text behind it is weighed against, while textBehind
    private(set) var cutOut: UIImage?
    private(set) var ground: TextBehindMap.Ground?
    /// The picture the map in front draws: the frame cut out while the text shows behind it, a frame that has no
    /// background of its own drawn as it is, and none until a cut-out frame has come
    var shownImage: UIImage? {
        // A mapper's frame of another size is from before the window changed size
        if target == .mapper && frame?.size != windowSize { return nil }
        guard textBehind else { return image }
        guard ground != nil else { return nil }
        return ground?.background == nil ? image : cutOut
    }
    /// Whether the map in front shows the console's text behind it, and so wants each frame cut out
    var textBehind = false {
        didSet {
            // The last frame to come, not the one shown: one still decoding without its cut-out would otherwise be
            // dropped for an older one, or, as the first, leave the map in front blank until the engine draws again
            if textBehind && !oldValue, let latest { onFrame(latest) }
        }
    }
    /// Why the engine refused the last request that it refused, until dismissed or another goes through
    var refusal: String? {
        didSet { refusalIsSize = false }
    }
    /// Whether the refusal shown is the size's, which a size the engine takes clears, and no other request's
    @ObservationIgnored private var refusalIsSize = false
    /// Counts the player's own requests (a tap's, a key's, a button's), each of which stops a glide on (MapCanvas)
    @ObservationIgnored private(set) var requests = 0

    /// Counts the walks the engine took, for the confirming tick
    private(set) var walks = 0

    /// Counts the rooms picked of those the search found, and shown
    private(set) var found = 0
    /// Whether the card up came up for one of those, though a room tapped since may have taken its place in it
    var cardIsOfFound: Bool { ofFound && rooms.room != nil }
    private var ofFound = false

    @ObservationIgnored private var asked: (size: Size, scale: Double)?
    @ObservationIgnored private var decoded = 0
    @ObservationIgnored private var latest: MapFrame?

    /// profile names the map's folder in the caches, so a profile's files left by a run that ended mid-save are the
    /// next run's to empty, not left for ever
    init(engine: any IEngine, target: MapTarget = .app, profile: String = "") {
        self.engine = engine
        self.target = target
        mover = MapMover(target: target, engine: engine)
        rooms = MapRooms(target: target, engine: engine, mover: mover)
        download = MapDownloadState(engine: engine)
        // MapFileWindow comes up in the main loop's next turn
        files = MapFileRun(engine: engine) { OverlayWindow.later(0.05, $0) }
        // A profile's name may hold a slash or begin with a dot, which a folder's must not; "%" escaped first, so no
        // two names meet
        let name = profile.lowercased().replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "/", with: "%2F")
        filesFolder = MapFileStaging.folder(caches: URL.cachesDirectory).appending(
            path: "_" + name, directoryHint: .isDirectory)
    }

    /// A frame from IFrontend.appMap, or IFrontend.map for the mapper window. Shown once decoded, with its view, so the
    /// picture and the moves drawn over it are always of one frame; a frame that comes while another decodes replaces
    /// it.
    func onFrame(_ frame: MapFrame?) {
        latest = frame
        decoded += 1
        let seq = decoded
        guard let frame, !frame.png.isEmpty else {
            show(nil, decoded: nil)
            return
        }
        let png = frame.png
        let wantsCutOut = textBehind
        Task.detached(priority: .userInitiated) {
            let decoded = MapPixels.decode(png, cutOut: wantsCutOut)
            await MainActor.run {
                guard seq == self.decoded else { return }
                self.show(frame, decoded: decoded)
            }
        }
    }

    private func show(_ frame: MapFrame?, decoded: MapPixels.Decoded?) {
        self.frame = frame
        image = decoded?.image
        tones = decoded?.tones
        cutOut = decoded?.cutOut
        ground = decoded?.ground
        mover.onFrame(frame?.view)
        rooms.onFrame(frame?.view)
    }

    /// Asks the engine for the map shown at size, in points, at scale pixels to the point; again only once either
    /// changes. The app's map is drawn at that size, none stopping it; the mapper window's at its own (windowSize), as
    /// sharp as it is shown there, with its rooms laid out in points, as the app's map's are.
    func ask(size: CGSize, scale: CGFloat) {
        engine.whenFree("size of \(target)") { [weak self] in self?.askNow(size: size, scale: scale) }
    }

    private func askNow(size: CGSize, scale: CGFloat) {
        let wanted: Size
        let within = min(max(Double(scale), 1), EngineLimits.maxAppMapScale)
        if target == .mapper {
            let fit = MapFit(
                frameW: windowSize.width, frameH: windowSize.height, box: PxRect(0, 0, size.width, size.height))
            if fit.scale <= 0 { return }
            // In hundredths, down, so a box a fraction of a point larger asks for no new map; kept as the size asked
            let render = min(max((fit.scale * Double(scale) * 100).rounded(.down) / 100, 1), EngineLimits.maxMapScale)
            wanted = Size(width: Int(render * 100), height: 0)
        } else {
            wanted = Size(width: Int(size.width.rounded(.down)), height: Int(size.height.rounded(.down)))
        }
        if let asked, asked.size == wanted, asked.scale == within { return }
        // A refused size is asked for again the next time the view asks, as the engine took none
        let sent = run(repeating: true) { () throws(EngineRefusal) in
            if target == .mapper {
                try engine.setMapScale(Double(wanted.width) / 100, density: within)
            } else {
                try engine.setAppMapSize(wanted.isEmpty ? .zero : wanted, scale: within)
            }
        }
        asked = sent ? (wanted, within) : nil
        if sent, refusalIsSize { refusal = nil }
        if !sent { refusalIsSize = true }
    }

    /// The map's last size forgotten, as the engine forgets it when its UI goes, so the next ask asks again: for the
    /// game screen to call as the profile's engine comes back, which nothing does yet. A refused size is asked again as
    /// the view next asks, as it appears or its size changes.
    func forgetSize() {
        asked = nil
    }

    /// Runs a request of the map, keeping why the engine refused it to show. False when refused. One that repeats, as a
    /// drag's moves and the size as the view's changes do, leaves the refusal shown when it goes through having sent
    /// nothing, as a move held back to send with the next does, so it does not come and go as the moves do; a move
    /// the engine took clears it. The moves of a drag that a map file began in wait for it, as the engine does nothing
    /// else meanwhile.
    @discardableResult
    func run(repeating: Bool = false, _ request: () throws(EngineRefusal) -> Void) -> Bool {
        if repeating, !engine.isFree {
            engine.whenFree("moves of \(target)") { [weak self] in self?.flushMoves() }
            return false
        }
        if !repeating { requests += 1 }
        let sentBefore = mover.sent
        do {
            try request()
            if !repeating || mover.sent != sentBefore { refusal = nil }
            return true
        } catch {
            refusal = error.reason
            return false
        }
    }

    /// What a tap (press) or a double tap (doubleClick) at, a point of the map as shown, does: on the room nearest it
    /// within reach of the map's pixels, or else on the point of the frame under it, while that is on the frame. A press
    /// shows the room it is on, or none; while an exit waits for its room, it leads it there instead, as a finger's
    /// double tap (tapped) does too, where VoiceOver's and the keyboard's walk still walk. A double tap walks to the
    /// room, as on the desktop.
    func touch(_ kind: PointerEvent.Kind, at: MapPoint, reach: Double, tapped: Bool = false) {
        guard frame != nil else { return }
        let room = mover.roomAt(at, reach: reach)
        if rooms.linking != nil, kind == .press || tapped {
            if let room { run { () throws(EngineRefusal) in try rooms.link(to: room.id) } }
            return
        }
        // Why the pointer was refused outlives the room's details coming, which would otherwise clear it unseen
        var pointerRefusal: String?
        if let sent = send(kind, room: room, at: at) {
            if sent && kind == .doubleClick, let room { walked(to: room.name, id: room.id) }
            if !sent { pointerRefusal = refusal }
        }
        if kind == .press { showRoom(room?.id) }
        if let pointerRefusal, refusal == nil { refusal = pointerRefusal }
    }

    /// Whether the engine took a tap or a double tap on room, or on the point at of the map as shown; nil off the frame
    private func send(_ kind: PointerEvent.Kind, room: MapRoomPlace?, at: MapPoint) -> Bool? {
        guard let frame else { return nil }
        let point = room.map { MapPoint($0.position.x, $0.position.y) } ?? mover.shift.invert(at)
        let onFrame =
            room != nil
            || (point.x >= 0 && point.y >= 0 && point.x < Double(frame.size.width)
                && point.y < Double(frame.size.height))
        guard onFrame else { return nil }
        // Qt::LeftButton; a tap is the press alone, on the finger's lift, so that a pinch selects nothing
        let event = PointerEvent(kind: kind, position: Point(x: point.x, y: point.y), button: 1, buttons: 1)
        return run { () throws(EngineRefusal) in
            if target == .mapper { try engine.mapPointer(event) } else { try engine.appMapPointer(event) }
        }
    }

    private func showRoom(_ room: Int?) {
        if rooms.room == nil { ofFound = false }
        if let room {
            run { () throws(EngineRefusal) in try rooms.ask(room) }
        } else {
            rooms.close()
        }
    }

    /// The windows that show the map to be read, as an iPad's can show one game
    @ObservationIgnored private var readers: Set<UUID> = []
    /// Where each window last had it to be read, until the player closed it there
    @ObservationIgnored private var lastRead: [UUID: MapPlace] = [:]
    /// It was closed in one window while another showed it
    @ObservationIgnored private var closed = false

    /// Where that window has the map to be read. Once no window has it, closed by the player, it shows no room and
    /// follows them again, as on Android: behind the text or in its corner it is not there to be moved or picked in.
    /// One that was beside the text and is not kept from there (besideOff) is only on too narrow a screen, as an iPad
    /// turned upright, and stays as it was for when that is wide again.
    func shows(_ place: MapPlace, in window: UUID, besideOff: Bool) {
        guard place == .none else {
            readers.insert(window)
            lastRead[window] = place
            closed = false
            return
        }
        readers.remove(window)
        if lastRead[window] == .inFront || lastRead[window] == .beside && besideOff {
            lastRead[window] = nil
            closed = true
        }
        putAway()
    }

    /// That window shows the game no more, which closes nothing itself
    func gone(_ window: UUID) {
        readers.remove(window)
        putAway()
    }

    private func putAway() {
        guard closed, readers.isEmpty else { return }
        closed = false
        rooms.close()
        // Ends a glide, whose next step would leave the player again
        requests += 1
        engine.whenFree("follow of \(target)") { [weak self] in
            // Opened again meanwhile, it may have been moved. Though it seems to follow already: a level or an area
            // just picked shows only once its frame is decoded. No refusal is told, as nobody asked
            guard let self, readers.isEmpty else { return }
            try? mover.followPlayer()
        }
    }

    /// A tap the map moved under before it was shown: its room, nil for none, and why the engine refused it
    struct Press {
        let room: Int?
        var refusal: String?
    }

    /// The first half of touch's press, for a tap the map is about to move under: the engine picks the room, for
    /// show(_:) to show
    func press(at: MapPoint, reach: Double) -> Press {
        let room = mover.roomAt(at, reach: reach)
        var press = Press(room: room?.id)
        if rooms.linking == nil, send(.press, room: room, at: at) == false { press.refusal = refusal }
        return press
    }

    /// The other half, once the map has moved: shows the room, or none, or leads the exit that waits for its room there
    func show(_ press: Press) {
        guard rooms.linking == nil else {
            if let room = press.room { run { () throws(EngineRefusal) in try rooms.link(to: room) } }
            return
        }
        showRoom(press.room)
        if refusal == nil { refusal = press.refusal }
    }

    /// Sends a drag's, a pinch's or a scroll's moves not yet sent, as it ends
    func flushMoves() {
        run(repeating: true) { () throws(EngineRefusal) in try mover.flush() }
    }

    /// Centres the map on a room the search found and shows it: its details come though the centring is refused, and
    /// why it was is kept
    func showFound(_ room: Int) {
        let centred = run { () throws(EngineRefusal) in try rooms.showRoom(room) }
        let kept = centred ? nil : refusal
        if run({ () throws(EngineRefusal) in try rooms.ask(room) }) {
            found += 1
            ofFound = true
        }
        if let kept, refusal == nil { refusal = kept }
    }

    /// Zooms in (in) or out about the map's middle, centre, by a quarter, as the zoom buttons do
    func zoom(in zoomIn: Bool, centre: MapPoint) {
        run { () throws(EngineRefusal) in
            try mover.move(dx: 0, dy: 0, zoom: zoomIn ? 1.25 : 1 / 1.25, about: centre, middle: centre, now: true)
        }
    }

    /// A mouse wheel's turn of notches, positive toward the player, at, a point of the map as shown: it zooms about it
    /// as desktop's map does (MapWheel), five times as far with control, at once while there is a view to move, and
    /// else by the engine, as Android's mapWheel does
    func wheel(notches: Double, control: Bool, at: MapPoint, centre: MapPoint) {
        // A wheel still turned as the engine takes a map file, whose map it is not for
        guard notches != 0, engine.isFree else { return }
        run { () throws(EngineRefusal) in
            if try mover.move(
                dx: 0, dy: 0, zoom: MapWheel.zoom(notches: notches, control: control), about: at, middle: centre,
                now: true)
            {
                return
            }
            let point = mover.shift.invert(at)
            let event = PointerEvent(
                kind: .wheel, position: Point(x: point.x, y: point.y),
                wheelY: MapWheel.wheelY(notches: notches, control: control))
            if target == .mapper { try engine.mapPointer(event) } else { try engine.appMapPointer(event) }
        }
    }

    /// Moves the map a third of its narrow side, as VoiceOver's scrolls and the arrow keys do
    func pan(x: Double, y: Double, centre: MapPoint) {
        guard let frame else { return }
        let side = Double(min(frame.size.width, frame.size.height)) / 3
        run { () throws(EngineRefusal) in
            try mover.move(dx: side * x, dy: side * y, zoom: 1, about: centre, middle: centre, now: true)
        }
    }

    /// Walks to room, with the confirming tick; name is its name where it is not the room shown. False when the engine
    /// refuses.
    @discardableResult
    func walk(_ room: Int, name: String? = nil) -> Bool {
        guard run({ () throws(EngineRefusal) in try rooms.walk(room) }) else { return false }
        walked(to: name ?? (rooms.room?.id == room ? rooms.room?.name ?? "" : ""), id: room)
        return true
    }

    // The tick, and VoiceOver told where the walk goes, as a sighted player sees the map move
    private func walked(to name: String, id: Int) {
        walks += 1
        let room = name.isEmpty ? String(localized: .roomUnnamed(id)) : name
        AccessibilityNotification.Announcement(String(localized: .mapWalking(room))).post()
    }
}
