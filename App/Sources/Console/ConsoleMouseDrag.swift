import SwiftUI
import UIKit

/// A drag over a console with a mouse's or a trackpad's main button held, which selects lines as on desktop: where it
/// began and where it is now, down from the console's top, and whether the button was let go. The scroll view's own pan
/// waits for it to fail, so it never also scrolls; a finger's drag and a trackpad's scroll never reach it, nor does a
/// drag of the scroll bar.
struct ConsoleMouseDrag: UIGestureRecognizerRepresentable {
    let width: CGFloat
    let onDrag: (_ from: CGFloat, _ to: CGFloat, _ ended: Bool) -> Void

    // How near the console's trailing edge a press is on the scroll bar, which the text keeps clear of
    fileprivate static let scrollBar: CGFloat = 12

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter
        var width: CGFloat = 0
        /// Where the button went down, from the console's top left: a pan begins only once it has moved some way from
        /// there, maybe to the next line, and counts its translation from where it began
        private(set) var pressed = CGPoint.zero

        init(converter: CoordinateSpaceConverter) {
            self.converter = converter
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            pressed = converter.convert(globalPoint: touch.location(in: nil), to: .local)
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
        recognizer.isEnabled = !UserDefaults.standard.bool(forKey: "probeNoMouse")
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.width = width
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let ended = recognizer.state == .ended || recognizer.state == .cancelled
        guard ended || recognizer.state == .began || recognizer.state == .changed else { return }
        onDrag(context.coordinator.pressed.y, context.converter.localLocation.y, ended)
    }
}

/// A drag of the mouse selecting lines, down from the console's top, and the line it began on once that is known
struct MouseSelection {
    var from: CGFloat
    var to: CGFloat
    var ended: Bool
    var anchor: Int64?
}
