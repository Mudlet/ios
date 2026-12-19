import MudletCore
import Observation
import SwiftUI
import UIKit

/// The app's own map (IEngine.setAppMapSize, IFrontend.appMap) as the map in front shows it: the last frame and its
/// picture, decoded off the main thread, its moves (mover) and rooms (rooms), and why the engine last refused one of
/// its requests, shown until dismissed or the next request goes through. The game screen's IFrontend gives it each
/// frame (onFrame) and the map's view asks for its size (ask).
@MainActor
@Observable
final class AppMapModel {
    let engine: any IEngine
    let mover: MapMover
    let rooms: MapRooms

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
        guard textBehind else { return image }
        guard ground != nil else { return nil }
        return ground?.background == nil ? image : cutOut
    }
    /// Whether the map in front shows the console's text behind it, and so wants each frame cut out
    var textBehind = false {
        didSet {
            if textBehind && !oldValue, let frame { onFrame(frame) }
        }
    }
    /// Why the engine refused the last request that it refused, until dismissed or another goes through
    var refusal: String? {
        didSet { if refusal == nil { toldRepeating = nil } }
    }
    /// Counts the refusals to tell: each of a tap's or a button's, so the same reason given twice is told twice, but of
    /// requests that repeat (a drag's moves, the size as the view's changes) only one that gives a new reason
    private(set) var refusals = 0
    @ObservationIgnored private var toldRepeating: String?
    /// The size last wanted, asked again once a request goes through while the engine refused it
    @ObservationIgnored private var wanted: (size: Size, scale: Double)?
    // While the size is asked, so that its going through asks nothing again
    @ObservationIgnored private var resending = false
    /// Counts the walks the engine took, for the confirming tick
    private(set) var walks = 0

    @ObservationIgnored private var asked: (size: Size, scale: Double)?
    @ObservationIgnored private var decoded = 0

    init(engine: any IEngine) {
        self.engine = engine
        mover = MapMover(target: .app, engine: engine)
        rooms = MapRooms(target: .app, engine: engine, mover: mover)
    }

    /// A frame from IFrontend.appMap. Shown once decoded, with its view, so the picture and the moves drawn over it are
    /// always of one frame; a frame that comes while another decodes replaces it.
    func onFrame(_ frame: MapFrame?) {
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

    /// Asks the engine for the map at size, in points, at scale pixels to the point; again only once either changes.
    /// None asks it to stop.
    func ask(size: CGSize, scale: CGFloat) {
        let wanted = Size(width: Int(size.width.rounded(.down)), height: Int(size.height.rounded(.down)))
        let within = min(max(Double(scale), 1), EngineLimits.maxAppMapScale)
        self.wanted = (wanted, within)
        if let asked, asked.size == wanted, asked.scale == within { return }
        // A refused size is asked for again the next time, as the engine took none; this one going through is no
        // other request to ask it again after
        resending = true
        let sent = run(repeating: true) { () throws(EngineRefusal) in
            try engine.setAppMapSize(wanted.isEmpty ? .zero : wanted, scale: within)
        }
        resending = false
        asked = sent ? (wanted, within) : nil
        // The engine took the size, so the map works again
        if sent { refusal = nil }
    }

    /// The map's last size forgotten, as the engine forgets it when its UI goes, so the next ask asks again
    func forgetSize() {
        asked = nil
    }

    /// Runs a request of the map, keeping why the engine refused it to show. False when refused. One that repeats, as a
    /// drag's moves and the size as the view's changes do, tells its refusal only when the reason is new, and leaves
    /// the refusal shown when it goes through: a move held back to send with the next goes through having sent
    /// nothing. The caller clears it once one reaches the engine (ask, flushed).
    @discardableResult
    func run(repeating: Bool = false, _ request: () throws(EngineRefusal) -> Void) -> Bool {
        let sentBefore = mover.sent
        do {
            try request()
            // A repeating request clears it too once it reached the engine: a move sent, not one held back
            if !repeating || mover.sent != sentBefore { refusal = nil }
            resendRefusedSize()
            return true
        } catch {
            if !repeating || toldRepeating != error.reason { refusals += 1 }
            refusal = error.reason
            // A tap's refusal between a drag's is told, so the drag's after it is new again
            toldRepeating = repeating ? error.reason : nil
            return false
        }
    }

    /// What a tap (press) or a double tap (doubleClick) at, a point of the map as shown, does: on the room nearest it
    /// within reach of the map's pixels, or else on the point of the frame under it, while that is on the frame. A press
    /// shows the room it is on, or none; while an exit waits for its room, it leads it there instead. A double tap
    /// walks to the room, as on the desktop.
    func touch(_ kind: PointerEvent.Kind, at: MapPoint, reach: Double) {
        guard let frame else { return }
        let room = mover.roomAt(at, reach: reach)
        if kind == .press, rooms.linking != nil {
            if let room { run { () throws(EngineRefusal) in try rooms.link(to: room.id) } }
            return
        }
        let point = room.map { MapPoint($0.position.x, $0.position.y) } ?? mover.shift.invert(at)
        // Why the pointer was refused outlives the room's details coming, which would otherwise clear it unseen
        var pointerRefusal: String?
        let onFrame =
            room != nil
            || (point.x >= 0 && point.y >= 0 && point.x < Double(frame.size.width)
                && point.y < Double(frame.size.height))
        if onFrame {
            // Qt::LeftButton; a tap is the press alone, on the finger's lift, so that a pinch selects nothing
            let event = PointerEvent(kind: kind, position: Point(x: point.x, y: point.y), button: 1, buttons: 1)
            let sent = run { () throws(EngineRefusal) in try engine.appMapPointer(event) }
            if sent && kind == .doubleClick, let room { walked(to: room.name, id: room.id) }
            if !sent { pointerRefusal = refusal }
        }
        if kind == .press {
            if let room {
                run { () throws(EngineRefusal) in try rooms.ask(room.id) }
            } else {
                rooms.close()
            }
        }
        if let pointerRefusal, refusal == nil { refusal = pointerRefusal }
    }

    /// Sends a drag's, a pinch's or a scroll's moves not yet sent, as it ends
    func flushMoves() {
        run(repeating: true) { () throws(EngineRefusal) in try mover.flush() }
    }

    // A size refused while the engine could not draw is asked again once it takes a request, as the view's size may
    // not change again to ask it
    private func resendRefusedSize() {
        guard asked == nil, let wanted, !resending else { return }
        resending = true
        defer { resending = false }
        ask(size: CGSize(width: wanted.size.width, height: wanted.size.height), scale: wanted.scale)
    }

    /// Centres the map on a room the search found and shows it: its details come though the centring is refused, and
    /// why it was is kept
    func showFound(_ room: Int) {
        let centred = run { () throws(EngineRefusal) in try rooms.showRoom(room) }
        let kept = centred ? nil : refusal
        run { () throws(EngineRefusal) in try rooms.ask(room) }
        if let kept, refusal == nil { refusal = kept }
    }

    /// Zooms in (in) or out about the map's middle, centre, by a quarter, as the zoom buttons do
    func zoom(in zoomIn: Bool, centre: MapPoint) {
        run { () throws(EngineRefusal) in
            try mover.move(dx: 0, dy: 0, zoom: zoomIn ? 1.25 : 1 / 1.25, about: centre, middle: centre, now: true)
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

    /// Walks to the room shown, with the confirming tick
    func walk(_ room: Int) {
        if run({ () throws(EngineRefusal) in try rooms.walk(room) }) {
            walked(to: rooms.room?.id == room ? rooms.room?.name ?? "" : "", id: room)
        }
    }

    // The tick, and VoiceOver told where the walk goes, as a sighted player sees the map move
    private func walked(to name: String, id: Int) {
        walks += 1
        let room = name.isEmpty ? String(localized: .roomUnnamed(id)) : name
        AccessibilityNotification.Announcement(String(localized: .mapWalking(room))).post()
    }
}
