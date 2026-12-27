import MudletCore
import SwiftUI
import UIKit

/// A drag over a console with a mouse's or a trackpad's main button held, which selects lines as on desktop: where it
/// began and where it is now, down from the console's top, and whether it only now began or the button was let go. The
/// scroll view's own pan waits for it to fail, so it never also scrolls; a finger's drag and a trackpad's scroll never
/// reach it, nor does a drag of the scroll bar.
struct ConsoleMouseDrag: UIGestureRecognizerRepresentable {
    let width: CGFloat
    /// The button went down, which a drag may follow
    let onPress: () -> Void
    let onDrag: (_ from: CGFloat, _ to: CGFloat, _ state: UIGestureRecognizer.State) -> Void

    // How near the console's trailing edge a press is on the scroll bar, which the text keeps clear of
    fileprivate static let scrollBar: CGFloat = 12

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter
        var width: CGFloat = 0
        var onPress: () -> Void = {}
        /// Where the button went down, from the console's top left: a pan begins only once it has moved some way from
        /// there, maybe to the next line, and counts its translation from where it began
        private(set) var pressed = CGPoint.zero

        init(converter: CoordinateSpaceConverter) {
            self.converter = converter
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            pressed = converter.convert(globalPoint: touch.location(in: nil), to: .local)
            onPress()
            return true
        }

        // Another button's press is the line's menu's
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            let mirrored = recognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let fromBar = mirrored ? pressed.x : width - pressed.x
            return recognizer.buttonMask.contains(.primary) && fromBar > ConsoleMouseDrag.scrollBar
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(converter: converter)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedTouchTypes = [UITouch.TouchType.indirectPointer.rawValue as NSNumber]
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.width = width
        context.coordinator.onPress = onPress
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        onDrag(context.coordinator.pressed.y, context.converter.localLocation.y, recognizer.state)
    }
}

/// A drag of the mouse selecting lines, down from the console's top, and the line it began on once that is known.
/// pressedAt is where the text was scrolled to as the button went down, as it may scroll before the line is known.
struct MouseSelection {
    /// How far down the text is scrolled, and its first line and the space held above the newest, from which that counts
    struct ScrolledTo {
        let offset: Double
        let first: Int?
        var space: CGFloat?
    }

    var from: CGFloat
    var to: CGFloat
    var pressedAt: ScrolledTo?
    var ended = false
    var anchor: Int64?

    /// Where the place the button went down on is with the text scrolled to now
    func began(at now: ScrolledTo?) -> CGFloat {
        // With the oldest lines dropped, or other space for them, the offset says nothing of how far the text moved
        guard let pressedAt, let now, pressedAt.first == now.first, pressedAt.space == now.space else { return from }
        return from - (now.offset - pressedAt.offset)
    }

    /// The drag kept to the lines up to last, those after it being gone, with left what that leaves of the lines it has
    /// selected. None if it began on a line that is gone and nothing is left: it would go on from one never dragged over
    func cut(to last: Int64, left: LineSelection?) -> MouseSelection? {
        guard let anchor, anchor > last else { return self }
        guard left != nil else { return nil }
        var kept = self
        kept.anchor = last
        return kept
    }
}

extension LineSelection {
    /// The selection of the lines up to last, those after it being gone; nil if none is left
    func cut(to last: Int64) -> LineSelection? {
        first > last ? nil : LineSelection(min(anchor, last), min(extent, last))
    }
}
