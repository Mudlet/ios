import MudletCore
import SwiftUI
import UIKit

/// The app's map, model's frame drawn as large as fits and moved by what the engine has not drawn yet: a drag pans it,
/// a pinch zooms it about where it began, a tap shows the room under it and a double tap walks there, each sent to the
/// engine as Android's map sends it. VoiceOver reads it as the map, viewed or edited and whether it follows the player;
/// a double tap selects the room in its middle, and its actions walk there, zoom, scroll it a third of the way, show
/// the level above or below, and centre it on the player. A hardware keyboard's arrows scroll it, + and - zoom it, Page
/// Up and Page Down show the level above or below, Return shows the room in its middle and Shift-Return walks there.
/// It takes the keyboard's focus as it shows only with takesFocus, as the map in front does, so that a map beside the
/// text leaves the keys to the input line. A trackpad's two-finger scroll pans it, and a right click on a room shows it,
/// as Android's map does.
struct MapCanvas: View {
    let model: AppMapModel
    var takesFocus = false

    // A room within this many points of a touch is the one touched, as a room is smaller than a finger at a low zoom
    private static let tapReach = 24.0

    @State private var lastPan = CGSize.zero
    @State private var lastMagnification = 1.0
    // True while a drag or pinch goes on: it resets on the gesture's end and on its cancelling, which calls no onEnded
    @GestureState private var moving = false
    // A hardware keyboard's keys reach the map only while it has the focus, which it takes as it shows
    @FocusState private var focused: Bool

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
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            // The engine's frame and its points run left to right in every language, as the game's map does
            .environment(\.layoutDirection, .leftToRight)
            .clipped()
            .contentShape(Rectangle())
            .gesture(moves(fit))
            .simultaneousGesture(taps(fit))
            .modifier(MapAccessibility(model: model, fit: fit))
            .gesture(
                MapScroll { dx, dy in
                    pan(dx: dx, dy: dy, fit)
                } onEnd: {
                    model.run(continuous: true) { () throws(EngineRefusal) in try model.mover.flush() }
                }
            )
            .gesture(MapRightClick { location in rightClick(location, fit) })
            .focusable()
            .focused($focused)
            .onAppear { if takesFocus { focused = true } }
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard let fit else { return .ignored }
                switch press.key {
                case .upArrow: model.pan(x: 0, y: 1, centre: fit.centre)
                case .downArrow: model.pan(x: 0, y: -1, centre: fit.centre)
                case .leftArrow: model.pan(x: 1, y: 0, centre: fit.centre)
                default: model.pan(x: -1, y: 0, centre: fit.centre)
                }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "+=-")) { press in
                guard let fit else { return .ignored }
                model.zoom(in: press.characters != "-", centre: fit.centre)
                return .handled
            }
            .onKeyPress(keys: [.pageUp, .pageDown]) { press in
                guard let view = model.frame != nil ? model.mover.view : nil else { return .ignored }
                let level =
                    press.key == .pageUp
                    ? view.levels.first(where: { $0 > view.level }) : view.levels.last(where: { $0 < view.level })
                guard let level else { return .ignored }
                model.run { () throws(EngineRefusal) in try model.rooms.showLevel(level) }
                return .handled
            }
            .onKeyPress(keys: [.return]) { press in
                guard let fit, fit.scale > 0 else { return .ignored }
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
            model.run(continuous: true) { () throws(EngineRefusal) in try model.mover.flush() }
        }
    }

    private func moves(_ fit: MapFit?) -> some Gesture {
        let pan = DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard let fit, fit.scale > 0 else { return }
                let dx = value.translation.width - lastPan.width
                let dy = value.translation.height - lastPan.height
                lastPan = value.translation
                model.run(continuous: true) { () throws(EngineRefusal) in
                    try model.mover.move(
                        dx: dx / fit.scale, dy: dy / fit.scale, zoom: 1, about: fit.centre, middle: fit.centre)
                }
            }
            .onEnded { _ in lastPan = .zero }
        let pinch = MagnifyGesture()
            .onChanged { value in
                guard let fit, let about = fit.toMap(value.startLocation.x, value.startLocation.y) else { return }
                let zoom = value.magnification / lastMagnification
                lastMagnification = value.magnification
                model.run(continuous: true) { () throws(EngineRefusal) in
                    try model.mover.move(dx: 0, dy: 0, zoom: zoom, about: about, middle: fit.centre)
                }
            }
            .onEnded { _ in lastMagnification = 1 }
        return pan.simultaneously(with: pinch).updating($moving) { _, moving, _ in moving = true }
    }

    private func taps(_ fit: MapFit?) -> some Gesture {
        let double = SpatialTapGesture(count: 2).onEnded { value in touch(.doubleClick, value.location, fit) }
        let single = SpatialTapGesture(count: 1).onEnded { value in touch(.press, value.location, fit) }
        return double.exclusively(before: single)
    }

    private func pan(dx: CGFloat, dy: CGFloat, _ fit: MapFit?) {
        guard let fit, fit.scale > 0 else { return }
        model.run(continuous: true) { () throws(EngineRefusal) in
            try model.mover.move(dx: dx / fit.scale, dy: dy / fit.scale, zoom: 1, about: fit.centre, middle: fit.centre)
        }
    }

    // As Android's: a right click shows the room it is on, and does nothing off a room or while an exit waits for one
    private func rightClick(_ location: CGPoint, _ fit: MapFit?) {
        guard let fit, fit.scale > 0, let at = fit.toMap(location.x, location.y), model.rooms.linking == nil,
            model.mover.roomAt(at, reach: Self.tapReach / fit.scale) != nil
        else { return }
        touch(.press, location, fit)
    }

    private func touch(_ kind: PointerEvent.Kind, _ location: CGPoint, _ fit: MapFit?) {
        guard let fit, fit.scale > 0, let at = fit.toMap(location.x, location.y) else { return }
        model.touch(kind, at: at, reach: Self.tapReach / fit.scale)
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
