import MudletCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A script's label taking the player's fingers and mouse, as `LabelTouch` reads them, where it draws; a clickable one
/// over the whole of it, and within a finger's size about it where no other is (`LabelTouchArea`). A finger held still shows its
/// tool tip too, as on Android. A click-through label takes none (`LabelWindowView`), and leaves them to what is under it.
struct LabelTouches: ViewModifier {
    let session: ScriptWindowsSession
    let placed: PlacedWindow
    /// The windows placed in what it is placed in, itself too, and the app's own controls among them
    let among: [DrawnWindow]
    let controls: [LayoutRect]
    /// Whether it is in a scroll box that scrolls, whose drags are the box's
    let inBox: Bool

    @State private var toolTip: String?
    @State private var hover = LabelHover()

    func body(content: Content) -> some View {
        let name = placed.window.name
        let label = session.state.labels[name]
        let clickable = label?.accessibleButton == true && label?.clickThrough != true
        let area = LabelTouchArea(placed, clickable: clickable, others: clickable ? others : [])
        content
            .modifier(TouchedWithin(rect: clickable ? area.rect : nil))
            .gesture(
                LabelGesture(
                    inBox: inBox,
                    entered: { hover.over },
                    pressed: {
                        hover.send = { session.touch(name, [$0]) }
                        hover.pressed(at: $0)
                    },
                    lifted: { hover.lifted(inside: $0) },
                    held: { toolTip = label.flatMap(Self.toolTip) },
                    send: { session.touch(name, $0) },
                    point: { area.point($0.x, $0.y) },
                    contains: { area.contains($0.x, $0.y) })
            )
            .onContinuousHover { phase in
                hover.send = { session.touch(name, [$0]) }
                switch phase {
                case .active(let at): hover.moved(to: area.point(at.x, at.y))
                case .ended: hover.ended()
                }
            }
            .anchorPreference(key: LabelToolTip.self, value: .bounds) { bounds in
                toolTip.map { LabelToolTip.Shown(text: $0, label: bounds) }
            }
            .task(id: toolTip) {
                guard toolTip != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                toolTip = nil
            }
    }

    // Only those within a finger's reach of a label smaller than one: a script may draw hundreds, and change them many
    // times a second
    private var others: [LayoutRect] {
        let own = placed.rect
        let least = LabelTouchArea.least
        guard own.w < least || own.h < least else { return [] }
        let reach = LayoutRect(own.x - least / 2, own.y - least / 2, own.w + least, own.h + least)
        return controls
            + among.map(\.placed).filter { $0.rect.intersect(reach) != nil && session.takesTouches($0.window) }
            .map(\.rect)
    }

    private static func toolTip(_ label: LabelInfo) -> String? {
        let text = RichText.parse(label.toolTip, baseSizePx: Float(LabelInfo.defaultFontPx)).plain
        return text.isEmpty ? nil : text
    }
}

/// The tool tip of the label a finger is held on, for the script windows to show over all of them
/// (`LabelToolTipView`)
struct LabelToolTip: PreferenceKey {
    struct Shown {
        let text: String
        let label: Anchor<CGRect>
    }

    static var defaultValue: Shown? { nil }

    static func reduce(value: inout Shown?, nextValue: () -> Shown?) { value = value ?? nextValue() }
}

/// A label's tool tip above the label, or below where there is no room, or over it where there is none there either. It takes no touches: the next one may be on the
/// menu that the finger held on the label opened
struct LabelToolTipView: View {
    let shown: LabelToolTip.Shown?
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            if let shown {
                let label = proxy[shown.label]
                let above = label.minY - size.height - 4
                let top = above >= 0 ? above : min(label.maxY + 4, max(proxy.size.height - size.height, 0))
                let half = size.width / 2
                Text(verbatim: shown.text)
                    .font(.callout)
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: {
                        size = $0
                    }
                    .position(
                        x: min(max(label.midX, half), max(proxy.size.width - half, half)),
                        y: top + size.height / 2)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Takes touches within rect alone, in the view's own points, which may be larger than the view; for nil, where it draws
private struct TouchedWithin: ViewModifier {
    let rect: LayoutRect?

    // Behind it, not about it: a condition about it would make the label anew, with its focus and what it has said, as
    // its script makes it a button
    func body(content: Content) -> some View {
        content.background {
            if let rect {
                Color.clear.contentShape(
                    .interaction, Path(CGRect(x: rect.x, y: rect.y, width: rect.w, height: rect.h)))
            }
        }
    }
}

/// A mouse with no button held over a label, as the desktop's label, which tracks it, gets it: enter, move and leave.
/// The leaving waits a moment, as a hover also ends when a button goes down, and none comes while one is: a leave then
/// would start the closing of the Geyser menu the click is about to open.
@MainActor
private final class LabelHover {
    static let leaveDelay = Duration.milliseconds(150)

    var send: (PointerEvent) -> Void = { _ in }
    private(set) var over = false
    private var down = false
    private var last = Point.zero
    private var leaving: Task<Void, Never>?
    /// The one whose leaving waits: said before another label is entered, as the desktop does
    private static weak var waiting: LabelHover?

    private func comes() {
        leaving?.cancel()
        leaving = nil
        if let other = Self.waiting, other !== self { other.leave() }
        Self.waiting = nil
    }

    private func leave() {
        leaving?.cancel()
        leaving = nil
        guard over else { return }
        over = false
        send(PointerEvent(kind: .leave, position: last))
    }

    func moved(to point: Point) {
        comes()
        guard !over || point != last else { return }
        last = point
        send(PointerEvent(kind: over ? .move : .enter, position: point))
        over = true
    }

    func ended() {
        leaving?.cancel()
        guard over, !down else { return }
        Self.waiting = self
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.leaveDelay)) != nil else { return }
            self?.leave()
        }
    }

    /// A finger comes down, or a mouse's button, at point, which enters the label where the hover has not
    func pressed(at point: Point?) {
        down = true
        comes()
        guard let point else { return }
        over = true
        last = point
    }

    /// The button lifts, inside the label, where the pointer hovers again as it next moves, or out of it
    func lifted(inside: Bool) {
        down = false
        if !inside { ended() }
    }
}

/// The touches of one finger, or of a mouse's button, on a label, sent as `LabelTouch` makes of them. A link in the
/// label's text is followed all the same, as on the desktop; a scroll box's pan, once it begins, ends it.
private struct LabelGesture: UIGestureRecognizerRepresentable {
    let inBox: Bool
    /// Whether the label has been told a mouse is over it
    let entered: () -> Bool
    /// Where, for a mouse
    let pressed: (Point?) -> Void
    /// Whether it lifted inside the label
    let lifted: (Bool) -> Void
    let held: () -> Void
    let send: ([PointerEvent]) -> Void
    let point: (CGPoint) -> Point
    let contains: (CGPoint) -> Bool

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter

        init(converter: CoordinateSpaceConverter) { self.converter = converter }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            // A link's tap, beside a tap; none once the finger is held or drags, which is the label's
            !(other is UIPanGestureRecognizer) && (recognizer as? LabelTouchRecognizer)?.isTheLabels != true
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(converter: converter) }

    func makeUIGestureRecognizer(context: Context) -> LabelTouchRecognizer {
        let recognizer = LabelTouchRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        update(recognizer, context.coordinator)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: LabelTouchRecognizer, context: Context) {
        update(recognizer, context.coordinator)
    }

    private func update(_ recognizer: LabelTouchRecognizer, _ coordinator: Coordinator) {
        recognizer.inBox = inBox
        recognizer.entered = entered
        recognizer.pressed = pressed
        recognizer.lifted = lifted
        recognizer.held = held
        recognizer.send = send
        recognizer.point = { [point, converter = coordinator.converter] in point(converter.localLocation) }
        recognizer.inside = { [contains, converter = coordinator.converter] in contains(converter.localLocation) }
    }
}

private final class LabelTouchRecognizer: UIGestureRecognizer {
    var inBox = false
    var entered: () -> Bool = { false }
    var pressed: (Point?) -> Void = { _ in }
    var lifted: (Bool) -> Void = { _ in }
    var held: () -> Void = {}
    var send: ([PointerEvent]) -> Void = { _ in }
    /// Where the finger is, in the label's own pixels
    var point: () -> Point = { .zero }
    var inside: () -> Bool = { false }

    var isTheLabels: Bool { touch.isTheLabels }

    private var touch = LabelTouch()
    private var finger: UITouch?
    private var start = CGPoint.zero
    private var last = CGPoint.zero
    private var holding: Task<Void, Never>?

    // The one finger followed, for the converter, which asks for this
    override func location(in view: UIView?) -> CGPoint {
        finger?.location(in: view) ?? super.location(in: view)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard finger == nil, let first = touches.first else {
            for other in touches { ignore(other, for: event) }
            return
        }
        for other in touches where other !== first { ignore(other, for: event) }
        finger = first
        start = first.location(in: nil)
        last = start
        let mouse = first.type == .indirectPointer
        // Qt's values are UIKit's: the lowest button held, or none for a finger, which is the left one
        let mask = event.buttonMask.rawValue
        let button = mouse && mask != 0 ? mask & -mask : PointerEvent.leftButton
        let known = mouse && entered()
        pressed(mouse ? point() : nil)
        send(
            touch.down(
                at: point(), time: .seconds(first.timestamp), mouse: mouse, button: button, inBox: inBox,
                entered: known))
        claim()
        guard touch.awaitsLongPress else { return }
        holding = Task { [weak self] in
            // Failed once a scroll box's pan has the touch, though UIKit may tell it so only as the finger lifts
            guard (try? await Task.sleep(for: LabelTouch.longPress)) != nil, let self, state == .possible,
                touch.awaitsLongPress
            else { return }
            send(touch.held())
            claim()
            held()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        follow(finger)
        claim()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        follow(finger)
        end(touch.up())
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        end(touch.cancelled())
        state = state == .possible ? .failed : .cancelled
    }

    // Also where another recognizer, as the scroll box's pan, has taken the touch
    override func reset() {
        super.reset()
        if finger != nil { end(touch.cancelled()) }
    }

    private func follow(_ finger: UITouch) {
        let at = finger.location(in: nil)
        guard at != last else { return }
        last = at
        send(touch.moved(to: point(), distance: hypot(at.x - start.x, at.y - start.y)))
    }

    // Recognized once the touch is the label's alone, which ends the others' (gestureRecognizer(_:should…:))
    private func claim() {
        guard touch.isTheLabels else { return }
        holding?.cancel()
        state = state == .possible ? .began : .changed
    }

    private func end(_ events: [PointerEvent]) {
        holding?.cancel()
        let there = inside()
        finger = nil
        send(events)
        lifted(there)
    }
}
