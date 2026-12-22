import MudletCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A script's label taking the player's fingers and mouse, as `LabelTouch` reads them, where it draws; a clickable one
/// over the whole of it, and within a finger's size about it where no other is (`LabelTouchArea`). A finger held still
/// shows its tool tip too, as on Android. A click-through label takes none (`LabelWindowView`), and leaves them to what
/// is under it.
struct LabelTouches: ViewModifier {
    let session: ScriptWindowsSession
    let placed: PlacedWindow
    let place: WindowPlace

    func body(content: Content) -> some View {
        let name = placed.window.name
        let label = session.state.labels[name]
        let clickable = label?.accessibleButton == true && label?.clickThrough != true
        let area = LabelTouchArea(
            placed, clickable: clickable, others: clickable ? others : [], bounds: place.bounds)
        content
            .modifier(TouchedWithin(rect: clickable ? area.rect : nil))
            .gesture(LabelGesture(session: session, name: name, area: area, inBox: place.inBox))
            .onContinuousHover { phase in
                switch phase {
                case .active(let at): session.hover(name, at: area.point(at.x, at.y))
                case .ended: session.hoverEnded(name)
                }
            }
            .onDisappear { session.gone(name) }
            .anchorPreference(key: LabelToolTip.self, value: .bounds) { bounds in
                guard session.toolTip?.label == name, let label else { return nil }
                let text = RichText.parse(label.toolTip, baseSizePx: Float(LabelInfo.defaultFontPx)).plain
                return text.isEmpty ? nil : LabelToolTip.Shown(text: text, label: bounds)
            }
    }

    // Only those within a finger's reach of a label smaller than one: a script may draw hundreds, and change them many
    // times a second
    private var others: [LayoutRect] {
        let own = placed.rect
        let least = LabelTouchArea.least
        guard own.w < least || own.h < least else { return [] }
        let reach = LayoutRect(own.x - least / 2, own.y - least / 2, own.w + least, own.h + least)
        return place.controls
            + place.windows.map(\.placed).filter { $0.rect.intersect(reach) != nil && session.takesTouches($0.window) }
            .map(\.rect)
    }
}

/// What a window is drawn among, for a label's touches
struct WindowPlace {
    /// The windows placed in what it is placed in, itself too
    var windows: [DrawnWindow]
    /// The app's own controls among them
    var controls: [LayoutRect] = []
    /// What they are placed in
    var bounds: LayoutRect
    /// Whether that is a scroll box that scrolls, or in one: its drags are the box's
    var inBox = false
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

/// A label's tool tip above the label, or below where there is no room, or over it where there is none there either. It
/// takes no touches: the next one may be on the menu that the finger held on the label opened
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

/// The touches of one finger, or of a mouse's button, on a label, sent as `LabelTouch` makes of them. A link in the
/// label's text is followed all the same, as on the desktop; a scroll box's pan, once it begins, ends it.
private struct LabelGesture: UIGestureRecognizerRepresentable {
    let session: ScriptWindowsSession
    let name: String
    let area: LabelTouchArea
    let inBox: Bool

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
        let recognizer = LabelTouchRecognizer(gesture: self, converter: context.coordinator.converter)
        recognizer.delegate = context.coordinator
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: LabelTouchRecognizer, context: Context) {
        recognizer.gesture = self
    }
}

private final class LabelTouchRecognizer: UIGestureRecognizer {
    var gesture: LabelGesture
    private let converter: LabelGesture.CoordinateSpaceConverter
    private var touch = LabelTouch()
    private var finger: UITouch?
    private var mouse = false
    /// Whether the label was hovered or is now, as a mouse's click or a hovering Pencil's tap ends the hover
    private var hovers = false
    private var start = CGPoint.zero
    private var last = CGPoint.zero
    private var holding: Task<Void, Never>?

    init(gesture: LabelGesture, converter: LabelGesture.CoordinateSpaceConverter) {
        self.gesture = gesture
        self.converter = converter
        super.init(target: nil, action: nil)
    }

    var isTheLabels: Bool { touch.isTheLabels }

    // The one finger followed, for the converter, which asks for this
    override func location(in view: UIView?) -> CGPoint {
        finger?.location(in: view) ?? super.location(in: view)
    }

    /// Where the finger is, in the label's own pixels
    private var point: Point {
        let at = converter.localLocation
        return gesture.area.point(at.x, at.y)
    }

    private func send(_ events: [PointerEvent]) {
        gesture.session.touch(gesture.name, events, mouse: mouse)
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
        mouse = first.type == .indirectPointer
        // Qt's values are UIKit's: the lowest button held, or none for a finger, which is the left one
        let mask = event.buttonMask.rawValue
        let entered = gesture.session.isHovered(gesture.name)
        hovers = mouse || entered
        if hovers { gesture.session.mouseButton(gesture.name, down: true) }
        send(
            touch.down(
                at: point, place: Point(x: start.x, y: start.y), time: .seconds(first.timestamp), mouse: mouse,
                button: mouse && mask != 0 ? mask & -mask : PointerEvent.leftButton, inBox: gesture.inBox,
                entered: entered))
        claim()
        guard touch.awaitsLongPress else { return }
        holding = Task { [weak self] in
            // Failed once a scroll box's pan has the touch, though UIKit may tell it so only as the finger lifts
            guard (try? await Task.sleep(for: LabelTouch.longPress)) != nil, let self, state == .possible,
                touch.awaitsLongPress
            else { return }
            send(touch.held())
            claim()
            gesture.session.showToolTip(gesture.name)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        if mouse { send(touch.buttons(held: event.buttonMask.rawValue)) }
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
        send(touch.moved(to: point, distance: hypot(at.x - start.x, at.y - start.y)))
    }

    // Recognized once the touch is the label's alone, which ends the others' (gestureRecognizer(_:should…:))
    private func claim() {
        guard touch.isTheLabels else { return }
        holding?.cancel()
        state = state == .possible ? .began : .changed
    }

    private func end(_ events: [PointerEvent]) {
        holding?.cancel()
        let at = converter.localLocation
        finger = nil
        send(events)
        if hovers {
            gesture.session.mouseButton(gesture.name, down: false, inside: gesture.area.contains(at.x, at.y))
        }
    }
}
