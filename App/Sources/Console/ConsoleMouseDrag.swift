import SwiftUI
import UIKit

/// A drag over a console with a mouse's or a trackpad's main button held, which selects lines as on desktop: where it
/// began and where it is now, down from the console's top, and whether the button was let go. The scroll view's own pan
/// waits for it to fail, so it never also scrolls; a finger's drag and a trackpad's scroll never reach it.
struct ConsoleMouseDrag: UIGestureRecognizerRepresentable {
    let onDrag: (_ from: CGFloat, _ to: CGFloat, _ ended: Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        // Another button's press is the line's menu's
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            recognizer.buttonMask.contains(.primary)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedTouchTypes = [UITouch.TouchType.indirectPointer.rawValue as NSNumber]
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let ended = recognizer.state == .ended || recognizer.state == .cancelled
        guard ended || recognizer.state == .began || recognizer.state == .changed else { return }
        let to = context.converter.localLocation.y
        onDrag(to - recognizer.translation(in: recognizer.view).y, to, ended)
    }
}

/// A drag of the mouse selecting lines, down from the console's top, and the line it began on once that is known
struct MouseSelection {
    var from: CGFloat
    var to: CGFloat
    var ended: Bool
    var anchor: Int64?
}
