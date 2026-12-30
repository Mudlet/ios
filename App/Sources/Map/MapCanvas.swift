import MudletCore
import SwiftUI
import UIKit

/// The app's map, model's frame drawn as large as fits and moved by what the engine has not drawn yet: a drag pans it,
/// and glides on when let go quickly, a pinch zooms it about where it began, a tap shows the room under it and a double
/// tap walks there, or zooms it about the finger if its second touch drags down or up, each sent to the engine as
/// Android's map sends it. VoiceOver reads it as the map, viewed or edited
/// and whether it follows the player; a double tap selects the room in its middle, and its actions walk there, zoom,
/// scroll it a third of the way, show the level above or below, and centre it on the player. A hardware keyboard's
/// arrows scroll it, + and - zoom it, Page Up and Page Down show the level above or below, Return shows the room in its
/// middle and Shift-Return walks there. It takes that keyboard's focus as it shows only with takesFocus, as the map in
/// front does, so that a map beside the text leaves the keys to the input line. A trackpad's two-finger scroll pans it,
/// where the desktop's and Android's zoom it (docs/divergences.md), and a right click on a room shows it, as Android's
/// map does.
struct MapCanvas: View {
    let model: AppMapModel
    var takesFocus = false
    /// Also from a field typed in, with a hardware keyboard
    var takesKeys = false
    /// Each asks for the hardware keyboard's focus, as of the room found that was picked, whose row has gone
    var focusRequests = 0

    // A room within this many points of a touch is the one touched, as a room is smaller than a finger at a low zoom
    private static let tapReach = 24.0

    @State private var lastPan = CGSize.zero
    /// The map gliding on after a flick, which the next touch stops
    @State private var glide: Task<Void, Never>?
    /// Whether the gesture under way pinched, after which it does not glide
    @State private var pinched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastMagnification = 1.0
    /// Whether the touch under way is a tap's second, which a drag zooms by
    @State private var secondTouch = MapSecondTouch(within: Self.secondTouchWithin)
    /// The tap before the touch that zooms the map, acted on once that ends: the room's card may move the map, which
    /// would jump under the finger
    @State private var firstTap: AppMapModel.Press?
    // True while a finger is down, as moving is
    @GestureState private var touching = false
    // True while a drag or pinch goes on: it resets on the gesture's end and on its cancelling, which calls no onEnded,
    // so a room drag cut short leaves no ghost and no room to move at the next pan's end
    @GestureState private var moving = false
    // A hardware keyboard's keys reach the map only while it has the focus, which it takes as it shows
    @FocusState private var focused: Bool
    @Environment(\.mapYieldsKeys) private var yields
    @Environment(\.keysAbove) private var keysAbove
    /// It had the focus as something came over the game
    @State private var yielded = false
    @State private var takingAgain: Task<Void, Never>?
    @State private var cover = CoverProbe()
    /// A drag that began on the room shown of an edited map: where it began, and how many places it has moved the room
    @State private var roomDrag: RoomDrag?

    struct RoomDrag: Equatable {
        /// The room dragged, which the drag's end moves, whatever room is shown by then
        var room: Int
        var start: MapPoint
        var east = 0
        var north = 0
    }

    /// At once, or as what is over the game has gone
    private func takeFocus() {
        if yields { yielded = true } else { focused = true }
    }

    /// Until the map keeps it: iOS drops a request made while what was over the game is still going
    private func takeFocusAgain() async {
        var held = 0
        for _ in 0..<20 where held < 2 {
            if cover.typingInWindow != nil || UIAccessibility.isVoiceOverRunning { return }
            if focused {
                held += 1
            } else {
                held = 0
                if !cover.covered { takeFocus() }
            }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let box = PxRect(0, 0, geometry.size.width, geometry.size.height)
            let fit = model.frame.map { MapFit(frameW: $0.size.width, frameH: $0.size.height, box: box) }
            ZStack(alignment: .topLeading) {
                Color.clear
                if let fit, let image = model.shownImage, fit.scale > 0 {
                    let shift = model.mover.shift
                    let width = fit.drawn.w * shift.scale
                    let height = fit.drawn.h * shift.scale
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: width, height: height)
                        .position(
                            x: fit.drawn.x + shift.x * fit.scale + width / 2,
                            y: fit.drawn.y + shift.y * fit.scale + height / 2
                        )
                        .accessibilityHidden(true)
                    if let ghost = ghostRect(fit) {
                        Rectangle()
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                            .frame(width: ghost.width, height: ghost.height)
                            .position(x: ghost.midX, y: ghost.midY)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            // The engine's frame and its points run left to right in every language, as the game's map does
            .environment(\.layoutDirection, .leftToRight)
            .clipped()
            .contentShape(Rectangle())
            .gesture(moves(fit))
            .simultaneousGesture(taps(fit))
            .simultaneousGesture(touches)
            .modifier(MapAccessibility(model: model, fit: fit))
            .gesture(
                MapScroll { dx, dy in
                    stopGlide()
                    pan(dx: dx, dy: dy, fit)
                } onEnd: {
                    model.flushMoves()
                }
            )
            .gesture(
                MapWheelScroll { scrolledY, location, control in
                    guard let fit, let at = fit.toMap(location.x, location.y) else { return }
                    stopGlide()
                    model.wheel(
                        notches: MapWheel.notches(scrolledY: scrolledY), control: control, at: at, centre: fit.centre)
                }
            )
            .gesture(MapRightClick { location in rightClick(location, fit) })
            // With a hardware keyboard alone, as a script's labels (`LabelClick`): else iOS puts its on-screen keyboard
            // up for the map as a menu opens
            //
            // Nor as a field gives its focus up to the open games' list, say: UIKit would give it to the game's screen for
            // the map, whatever is over it, and the list would have no Escape and no arrows
            .focusable(PadConditions.shared.hardwareKeyboard && !yields)
            .focused($focused)
            .onChange(of: focused) { _, now in
                if !yields { yielded = now }
            }
            .onChange(of: yields) { _, now in
                takingAgain?.cancel()
                guard !now, yielded else { return }
                takingAgain = Task { await takeFocusAgain() }
            }
            .onAppear {
                guard takesFocus else { return }
                takeFocus()
                // The map gets the room the on-screen keyboard took, as on Android
                takingAgain = Task {
                    // With a hardware keyboard the line of the game just opened is typed in, and would keep its keys
                    guard PadConditions.shared.hardwareKeyboard else {
                        cover.typing?.resignFirstResponder()
                        return
                    }
                    guard !UIAccessibility.isVoiceOverRunning else { return }
                    // Not from the search of an iPad's list, over the game. The caret's never go on under the map, as a
                    // line's typing may
                    let keys = cover.keys
                    if keys is KeysTaker.TakerView || takesKeys && !(keys is UISearchTextField) { keys?.giveKeysUp() }
                    await takeFocusAgain()
                }
            }
            .coverProbe(cover)
            // One connected while the map shows, or back from its sleep: a turn later, once the map can take the focus
            .onChange(of: PadConditions.shared.hardwareKeyboard) { _, attached in
                guard attached && takesFocus else { return }
                Task { if cover.typingInWindow == nil { takeFocus() } }
            }
            .onChange(of: focusRequests) {
                Task { if cover.typingInWindow == nil { takeFocus() } }
            }
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard let fit, !keysAbove.take(press) else { return .ignored }
                switch press.key {
                case .upArrow: model.pan(x: 0, y: 1, centre: fit.centre)
                case .downArrow: model.pan(x: 0, y: -1, centre: fit.centre)
                case .leftArrow: model.pan(x: 1, y: 0, centre: fit.centre)
                default: model.pan(x: -1, y: 0, centre: fit.centre)
                }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "+=-")) { press in
                guard let fit, !keysAbove.take(press) else { return .ignored }
                model.zoom(in: press.characters != "-", centre: fit.centre)
                return .handled
            }
            .onKeyPress(keys: [.pageUp, .pageDown]) { press in
                guard let view = model.frame != nil ? model.mover.view : nil, !keysAbove.take(press) else {
                    return .ignored
                }
                let level =
                    press.key == .pageUp
                    ? view.levels.first(where: { $0 > view.level }) : view.levels.last(where: { $0 < view.level })
                guard let level else { return .ignored }
                model.run { () throws(EngineRefusal) in try model.rooms.showLevel(level) }
                return .handled
            }
            .onKeyPress(keys: [.return]) { press in
                guard let fit, fit.scale > 0, !keysAbove.take(press) else { return .ignored }
                let kind: PointerEvent.Kind = press.modifiers.contains(.shift) ? .doubleClick : .press
                model.touch(kind, at: fit.centre, reach: Self.tapReach / fit.scale)
                return .handled
            }
        }
        .sensoryFeedback(.success, trigger: model.walks)
        .onChange(of: moving) { _, now in
            guard !now else { return }
            lastPan = .zero
            lastMagnification = 1
            model.flushMoves()
            showFirstTap()
            // After the drag's onEnded, which moves the room, has had its turn: a gesture's state may reset first
            Task {
                roomDrag = nil
                pinched = false
            }
        }
        .onChange(of: touching) { _, now in
            guard !now else { return }
            // After onEnded, as above
            Task {
                guard !touching else { return }
                secondTouch.over()
                // A flick told of only as it lifts may never have been moving
                if !moving { showFirstTap() }
            }
        }
        .modifier(MapAnnouncements(model: model))
        .onDisappear { stopGlide() }
    }

    // XCUITest cannot touch again as soon after a tap as a finger does: a UI test gives it longer
    private static var secondTouchWithin: Double {
        #if DEBUG
            let seconds = UserDefaults.standard.double(forKey: "mapSecondTouchWithin")
            if seconds > 0 { return seconds }
        #endif
        return MapSecondTouch.within
    }

    // Where and when each touch went down and lifted, tap or drag
    private var touches: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { wentDown($0) }
            .onEnded { value in
                secondTouch.up(
                    Point(x: value.location.x, y: value.location.y), time: value.time.timeIntervalSinceReferenceDate)
            }
            .updating($touching) { _, touching, _ in touching = true }
    }

    private func wentDown(_ value: DragGesture.Value) {
        let at = Point(x: value.startLocation.x, y: value.startLocation.y)
        // Told of each move: the state is written, and the map drawn again, only for another touch
        guard secondTouch.isNew(at) else { return }
        secondTouch.down(at, time: value.time.timeIntervalSinceReferenceDate)
        // The finger a pinch leaves on the map may be told of as another touch
        if pinched { secondTouch.moves() }
    }

    private func moves(_ fit: MapFit?) -> some Gesture {
        let pan = DragGesture(minimumDistance: MapSecondTouch.dragDistance)
            .onChanged { value in
                guard let fit, fit.scale > 0 else { return }
                if lastPan == .zero {
                    stopGlide()
                    // SwiftUI promises no order between this and touches
                    wentDown(value)
                    secondTouch.moves()
                }
                if secondTouch.isSecond, !pinched {
                    keepFirstTap(fit)
                    zoom(byDrag: value, fit)
                    return
                }
                // Not while a pinch goes on, which zooms the map under where the drag began
                if lastPan == .zero, roomDrag == nil, lastMagnification == 1,
                    let start = roomDragStart(value.startLocation, fit),
                    let shown = model.rooms.room
                {
                    roomDrag = RoomDrag(room: shown.id, start: start)
                }
                if var drag = roomDrag {
                    if let at = fit.toMap(value.location.x, value.location.y) {
                        let moved = model.mover.roomsMoved(from: drag.start, to: at)
                        drag.east = moved?.east ?? 0
                        drag.north = moved?.north ?? 0
                        roomDrag = drag
                    }
                    lastPan = value.translation
                    return
                }
                let dx = value.translation.width - lastPan.width
                let dy = value.translation.height - lastPan.height
                lastPan = value.translation
                model.run(repeating: true) { () throws(EngineRefusal) in
                    try model.mover.move(
                        dx: dx / fit.scale, dy: dy / fit.scale, zoom: 1, about: fit.centre, middle: fit.centre)
                }
            }
            .onEnded { value in
                lastPan = .zero
                if let drag = roomDrag {
                    roomDrag = nil
                    guard drag.east != 0 || drag.north != 0, let room = model.rooms.room, room.id == drag.room
                    else { return }
                    let place = MapEditing.dragged(room, east: drag.east, north: drag.north)
                    // The drag may have begun before the engine took a map file, which the room may not be in then
                    guard model.engine.isFree else { return }
                    model.run { () throws(EngineRefusal) in
                        try model.rooms.edit(room.id, edit: RoomEdit(position: place))
                    }
                    return
                }
                // A drag let go quickly glides on, as Android's map does; not one that zoomed, nor while a pinch goes
                // on, nor with Reduce Motion on
                guard let fit, fit.scale > 0, !pinched, !secondTouch.isSecond, !reduceMotion,
                    hypot(value.velocity.width, value.velocity.height) >= Self.minFlingSpeed
                else { return }
                glide = Task { await glideOn(value.velocity, fit) }
            }
        let pinch = MagnifyGesture()
            .onChanged { value in
                guard let fit, let about = fit.toMap(value.startLocation.x, value.startLocation.y) else { return }
                stopGlide()
                if !pinched {
                    keepFirstTap(fit)
                    secondTouch.moves()
                }
                pinched = true
                let zoom = value.magnification / lastMagnification
                lastMagnification = value.magnification
                // A room drag that a pinch joins moves no room: its start was on the map at the zoom before
                roomDrag = nil
                model.run(repeating: true) { () throws(EngineRefusal) in
                    try model.mover.move(dx: 0, dy: 0, zoom: zoom, about: about, middle: fit.centre)
                }
            }
            .onEnded { _ in lastMagnification = 1 }
        return pan.simultaneously(with: pinch).updating($moving) { _, moving, _ in moving = true }
    }

    // The room of a tap whose second touch is about to zoom the map, while it is still under it
    private func keepFirstTap(_ fit: MapFit) {
        guard fit.scale > 0, let tap = secondTouch.takeWaitingTap(), let at = fit.toMap(tap.x, tap.y) else { return }
        firstTap = model.press(at: at, reach: Self.tapReach / fit.scale)
    }

    private func showFirstTap() {
        guard let tap = firstTap else { return }
        firstTap = nil
        model.show(tap)
    }

    // A double tap whose second touch drags zooms the map about where that went down, as Android's does; a second
    // finger makes it a pinch, which moves takes on
    private func zoom(byDrag value: DragGesture.Value, _ fit: MapFit) {
        let down = value.translation.height - lastPan.height
        lastPan = value.translation
        guard let about = fit.toMap(value.startLocation.x, value.startLocation.y) else { return }
        model.run(repeating: true) { () throws(EngineRefusal) in
            try model.mover.move(
                dx: 0, dy: 0, zoom: MapSecondTouch.zoom(draggedDown: down), about: about, middle: fit.centre)
        }
    }

    // Where a drag that begins at location, on the room shown of an edited map, began on the map as shown; nil for a
    // drag that pans it
    private func roomDragStart(_ location: CGPoint, _ fit: MapFit) -> MapPoint? {
        guard model.frame?.viewOnly == false, let shown = model.rooms.room,
            let at = fit.toMap(location.x, location.y),
            model.mover.roomAt(at, reach: Self.tapReach / fit.scale)?.id == shown.id
        else { return nil }
        return at
    }

    // Where the room dragged will go, outlined in the view's points while the finger moves
    private func ghostRect(_ fit: MapFit) -> CGRect? {
        guard let drag = roomDrag, let view = model.mover.view, let shown = model.rooms.room,
            let place = view.rooms.first(where: { $0.id == shown.id })
        else { return nil }
        let at = model.mover.shown(place)
        let cell = view.roomSize * model.mover.shift.scale
        let x = fit.drawn.x + (at.x + Double(drag.east) * cell) * fit.scale
        let y = fit.drawn.y + (at.y - Double(drag.north) * cell) * fit.scale
        let side = cell * fit.scale * 0.8
        return CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
    }

    // A drag let go slower than this, in points a second, does not glide on, as on Android; a glide stops below the
    // second
    private static let minFlingSpeed = 50.0
    private static let stopSpeed = 10.0

    private func stopGlide() {
        glide?.cancel()
        glide = nil
    }

    // The map moved on at velocity, in points a second, slowing as a scroll view's normal deceleration does, until it
    // is slow enough to stop, is stopped, a move is refused or the player asks anything else of the map, a key's or
    // VoiceOver's move among them; what it moved is sent as it ends
    private func glideOn(_ velocity: CGSize, _ fit: MapFit) async {
        var speed = velocity
        var last = ContinuousClock.now
        let requests = model.requests
        while hypot(speed.width, speed.height) >= Self.stopSpeed {
            do {
                try await Task.sleep(for: .milliseconds(16))
            } catch {
                // Stopped by a touch, which may move nothing to send what this one moved
                model.flushMoves()
                return
            }
            guard model.requests == requests else { break }
            let now = ContinuousClock.now
            let elapsed = now - last
            last = now
            let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
            let dx = speed.width * ms / 1000
            let dy = speed.height * ms / 1000
            let moved = model.run(repeating: true) { () throws(EngineRefusal) in
                try model.mover.move(
                    dx: dx / fit.scale, dy: dy / fit.scale, zoom: 1, about: fit.centre, middle: fit.centre)
            }
            guard moved else { return }
            let kept = pow(UIScrollView.DecelerationRate.normal.rawValue, ms)
            speed = CGSize(width: speed.width * kept, height: speed.height * kept)
        }
        model.flushMoves()
    }

    private func taps(_ fit: MapFit?) -> some Gesture {
        // The first tap waits for the second. Where that zoomed there is no walk, and the first is acted on as the zoom
        // ends (firstTap)
        let double = SpatialTapGesture(count: 2).onEnded { value in
            guard !secondTouch.zoomed else { return }
            stopGlide()
            touch(.doubleClick, value.location, fit)
        }
        let single = SpatialTapGesture(count: 1).onEnded { value in
            guard !secondTouch.zoomed else { return }
            secondTouch.tapped(Point(x: value.location.x, y: value.location.y))
            stopGlide()
            touch(.press, value.location, fit)
        }
        return double.exclusively(before: single)
    }

    private func pan(dx: CGFloat, dy: CGFloat, _ fit: MapFit?) {
        guard let fit, fit.scale > 0 else { return }
        model.run(repeating: true) { () throws(EngineRefusal) in
            try model.mover.move(dx: dx / fit.scale, dy: dy / fit.scale, zoom: 1, about: fit.centre, middle: fit.centre)
        }
    }

    // As Android's: a right click shows the room it is on, and does nothing off a room or while an exit waits for one
    private func rightClick(_ location: CGPoint, _ fit: MapFit?) {
        secondTouch.rightClicked()
        guard let fit, fit.scale > 0, let at = fit.toMap(location.x, location.y), model.rooms.linking == nil,
            model.mover.roomAt(at, reach: Self.tapReach / fit.scale) != nil
        else { return }
        touch(.press, location, fit)
    }

    private func touch(_ kind: PointerEvent.Kind, _ location: CGPoint, _ fit: MapFit?) {
        guard let fit, fit.scale > 0, let at = fit.toMap(location.x, location.y) else { return }
        model.touch(kind, at: at, reach: Self.tapReach / fit.scale, tapped: true)
    }
}

/// A trackpad's two-finger scroll, which SwiftUI's DragGesture never sees, as a pan by the points it moved since the last
/// call, and its end (onEnd), which sends what the moves have not yet; touches are left to the map's own gestures
private struct MapScroll: UIGestureRecognizerRepresentable {
    let onPan: (CGFloat, CGFloat) -> Void
    let onEnd: () -> Void

    init(_ onPan: @escaping (CGFloat, CGFloat) -> Void, onEnd: @escaping () -> Void) {
        self.onPan = onPan
        self.onEnd = onEnd
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .continuous
        recognizer.allowedTouchTypes = []
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .changed, .ended:
            let moved = recognizer.translation(in: recognizer.view)
            recognizer.setTranslation(.zero, in: recognizer.view)
            onPan(moved.x, moved.y)
            if recognizer.state == .ended { onEnd() }
        case .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }
}

/// A mouse wheel's notches (a discrete scroll, which a trackpad never sends): the points scrolled down since the last
/// call, where the pointer is, and whether Control is held
private struct MapWheelScroll: UIGestureRecognizerRepresentable {
    let onScroll: (CGFloat, CGPoint, Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .discrete
        recognizer.allowedTouchTypes = []
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard recognizer.state == .began || recognizer.state == .changed || recognizer.state == .ended else { return }
        let moved = recognizer.translation(in: recognizer.view)
        recognizer.setTranslation(.zero, in: recognizer.view)
        if moved.y != 0 {
            onScroll(moved.y, context.converter.localLocation, recognizer.modifierFlags.contains(.control))
        }
    }
}

/// A mouse's or trackpad's secondary click, at where it was in the map's own space
private struct MapRightClick: UIGestureRecognizerRepresentable {
    let onClick: (CGPoint) -> Void

    init(_ onClick: @escaping (CGPoint) -> Void) { self.onClick = onClick }

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.buttonMaskRequired = .secondary
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        onClick(context.converter.localLocation)
    }
}

/// What VoiceOver reads of the map and does with it
private struct MapAccessibility: ViewModifier {
    let model: AppMapModel
    let fit: MapFit?
    @Environment(\.layoutDirection) private var layoutDirection

    func body(content: Content) -> some View {
        let view = model.frame != nil ? model.mover.view : nil
        let reach = fit.map { 24 / max($0.scale, 0.01) } ?? 0
        content
            .accessibilityElement()
            .accessibilityLabel(model.frame != nil ? Text(.mapDescription) : Text(.mapNotDrawn))
            .accessibilityValue(state)
            .accessibilityAction {
                if let fit { model.touch(.press, at: fit.centre, reach: reach) }
            }
            .accessibilityZoomAction { action in
                guard let fit else { return }
                model.zoom(in: action.direction == .zoomIn, centre: fit.centre)
            }
            .accessibilityScrollAction { edge in
                guard let fit else { return }
                // The map runs left to right in every language, while the edges follow the app's: leading is east
                // right to left
                let west: Double = layoutDirection == .rightToLeft ? -1 : 1
                switch edge {
                case .top: model.pan(x: 0, y: 1, centre: fit.centre)
                case .bottom: model.pan(x: 0, y: -1, centre: fit.centre)
                case .leading: model.pan(x: west, y: 0, centre: fit.centre)
                case .trailing: model.pan(x: -west, y: 0, centre: fit.centre)
                }
            }
            .accessibilityActions {
                if let fit {
                    Button {
                        model.touch(.doubleClick, at: fit.centre, reach: reach)
                    } label: {
                        Text(.mapWalkToMiddle)
                    }
                    Button {
                        model.zoom(in: true, centre: fit.centre)
                    } label: {
                        Text(.mapZoomIn)
                    }
                    Button {
                        model.zoom(in: false, centre: fit.centre)
                    } label: {
                        Text(.mapZoomOut)
                    }
                }
                if let view, let above = view.levels.first(where: { $0 > view.level }) {
                    Button {
                        model.run { () throws(EngineRefusal) in try model.rooms.showLevel(above) }
                    } label: {
                        Text(.mapLevelUp)
                    }
                }
                if let view, let below = view.levels.last(where: { $0 < view.level }) {
                    Button {
                        model.run { () throws(EngineRefusal) in try model.rooms.showLevel(below) }
                    } label: {
                        Text(.mapLevelDown)
                    }
                }
                if view != nil && !model.mover.following {
                    Button {
                        model.run { () throws(EngineRefusal) in try model.mover.followPlayer() }
                    } label: {
                        Text(.mapFollow)
                    }
                }
            }
    }

    private var state: Text {
        let mode: LocalizedStringResource = model.frame?.viewOnly == false ? .mapEditing : .mapViewing
        return model.mover.following ? Text(mode) : Text(.mapNotFollowing(String(localized: mode)))
    }
}
