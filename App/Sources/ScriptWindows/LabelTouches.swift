import MudletCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A script's label taking the player's fingers and mouse, as `LabelTouch` reads them, where it draws; a clickable one
/// over the whole of it, and never less than a finger's size about it (`LabelTouchArea`). A finger held still shows its
/// tool tip too, as on Android. A click-through label takes none (`LabelWindowView`), and leaves them to what is under it.
struct LabelTouches: ViewModifier {
    let session: ScriptWindowsSession
    let placed: PlacedWindow
    /// Whether it is in a scroll box that scrolls, whose drags are the box's
    let inBox: Bool

    @State private var toolTip: String?
    @State private var hover = LabelHover()

    func body(content: Content) -> some View {
        let name = placed.window.name
        let label = session.state.labels[name]
        let clickable = label?.accessibleButton == true && label?.clickThrough != true
        let area = LabelTouchArea(placed, clickable: clickable)
        content
            .modifier(TouchedWithin(rect: clickable ? area.rect : nil))
            .gesture(
                LabelGesture(
                    inBox: inBox,
                    touching: { hover.touching($0) },
                    held: { toolTip = label.flatMap(Self.toolTip) },
                    send: { session.touch(name, $0) },
                    point: { area.point($0.x, $0.y) })
            )
            .onContinuousHover { phase in
                hover.send = { session.touch(name, [$0]) }
                switch phase {
                case .active(let at): hover.moved(to: area.point(at.x, at.y))
                case .ended: hover.ended()
                }
            }
            .popover(isPresented: showsToolTip) {
                Text(verbatim: toolTip ?? "")
                    .padding()
                    .presentationCompactAdaptation(.popover)
            }
            .task(id: toolTip) {
                guard toolTip != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                toolTip = nil
            }
    }

    private var showsToolTip: Binding<Bool> {
        Binding {
            toolTip != nil
        } set: {
            if !$0 { toolTip = nil }
        }
    }

    private static func toolTip(_ label: LabelInfo) -> String? {
        let text = RichText.parse(label.toolTip, baseSizePx: Float(LabelInfo.defaultFontPx)).plain
        return text.isEmpty ? nil : text
    }
}

/// Takes touches within rect alone, in the view's own points, which may be larger than the view; for nil, where it draws
private struct TouchedWithin: ViewModifier {
    let rect: LayoutRect?

    func body(content: Content) -> some View {
        if let rect {
            content.contentShape(.interaction, Path(CGRect(x: rect.x, y: rect.y, width: rect.w, height: rect.h)))
        } else {
            content
        }
    }
}

/// A mouse with no button held over a label, as the desktop's label, which tracks it, gets it: enter, move and leave.
/// The leaving waits a moment, as a hover also ends when a button goes down: a leave then would start the closing of the
/// Geyser menu the click is about to open.
@MainActor
private final class LabelHover {
    static let leaveDelay = Duration.milliseconds(150)

    var send: (PointerEvent) -> Void = { _ in }
    private var over = false
    private var last = Point.zero
    private var leaving: Task<Void, Never>?

    func moved(to point: Point) {
        leaving?.cancel()
        guard !over || point != last else { return }
        last = point
        send(PointerEvent(kind: over ? .move : .enter, position: point))
        over = true
    }

    func ended() {
        leaving?.cancel()
        guard over else { return }
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.leaveDelay)) != nil, let self else { return }
            over = false
            send(PointerEvent(kind: .leave, position: last))
        }
    }

    /// A button or finger comes down on the label, or lifts, after which the pointer hovers again if it is still there
    func touching(_ down: Bool) {
        if down { leaving?.cancel() } else { ended() }
    }
}

/// The touches of one finger, or of a mouse's button, on a label, sent as `LabelTouch` makes of them. A link in the
/// label's text is followed all the same, as on the desktop; a scroll box's pan, once it begins, ends it.
private struct LabelGesture: UIGestureRecognizerRepresentable {
    let inBox: Bool
    let touching: (Bool) -> Void
    let held: () -> Void
    let send: ([PointerEvent]) -> Void
    let point: (CGPoint) -> Point

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter

        init(converter: CoordinateSpaceConverter) { self.converter = converter }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            !(other is UIPanGestureRecognizer)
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
        recognizer.touching = touching
        recognizer.held = held
        recognizer.send = send
        recognizer.point = { [point, converter = coordinator.converter] in point(converter.localLocation) }
    }
}

private final class LabelTouchRecognizer: UIGestureRecognizer {
    var inBox = false
    var touching: (Bool) -> Void = { _ in }
    var held: () -> Void = {}
    var send: ([PointerEvent]) -> Void = { _ in }
    /// Where the finger is, in the label's own pixels
    var point: () -> Point = { .zero }

    private var touch = LabelTouch()
    private var finger: UITouch?
    private var start = CGPoint.zero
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
        touching(true)
        send(
            touch.down(
                at: point(), time: .seconds(first.timestamp), mouse: first.type == .indirectPointer,
                rightButton: event.buttonMask.contains(.secondary), inBox: inBox))
        claim()
        guard touch.awaitsLongPress else { return }
        holding = Task { [weak self] in
            guard (try? await Task.sleep(for: LabelTouch.longPress)) != nil, let self, touch.awaitsLongPress else {
                return
            }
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
        send(touch.moved(to: point(), distance: hypot(at.x - start.x, at.y - start.y)))
    }

    // Recognized once the touch is the label's alone, which ends the others'
    private func claim() {
        guard touch.isTheLabels else { return }
        holding?.cancel()
        state = state == .possible ? .began : .changed
    }

    private func end(_ events: [PointerEvent]) {
        holding?.cancel()
        finger = nil
        send(events)
        touching(false)
    }
}
