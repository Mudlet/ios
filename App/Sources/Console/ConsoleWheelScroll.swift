import MudletCore
import SwiftUI
import UIKit

/// A mouse wheel's notches on a console (a discrete scroll, which a trackpad never sends), handed on as the notches
/// turned toward the player, with Shift and Control, for the console to scroll by desktop's rows (`ConsoleWheel`).
/// The scroll view's own pan waits for it to fail, so a notch never also scrolls by UIKit's distance; a trackpad's
/// scroll and a finger's drag never reach it, and stay the scroll view's.
struct ConsoleWheelScroll: UIGestureRecognizerRepresentable {
    let onNotches: (_ notches: Double, _ shift: Bool, _ control: Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .discrete
        recognizer.allowedTouchTypes = []
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard recognizer.state == .began || recognizer.state == .changed || recognizer.state == .ended else { return }
        let moved = recognizer.translation(in: recognizer.view)
        recognizer.setTranslation(.zero, in: recognizer.view)
        guard moved.y != 0 else { return }
        let held = recognizer.modifierFlags
        onNotches(MapWheel.notches(scrolledY: moved.y), held.contains(.shift), held.contains(.control))
    }
}

/// Tells of a mouse wheel's notches over a list, which scrolls by them itself
struct WheelTurn: UIGestureRecognizerRepresentable {
    let turned: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .discrete
        recognizer.allowedTouchTypes = []
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        if recognizer.state == .began || recognizer.state == .changed { turned() }
    }
}
