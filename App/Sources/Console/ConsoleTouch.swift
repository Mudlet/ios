import SwiftUI
import UIKit

/// Tells when a finger or a mouse's button goes down on a console and when it is up again, which the scroll view's phases
/// do not: a finger that rests on the text changes none. A second finger, a pinch's, ends it too. It takes no touch from
/// anything else, as it never recognises one, and nothing that does ends it.
struct ConsoleTouch: UIGestureRecognizerRepresentable {
    let onTouch: (_ down: Bool) -> Void

    final class Recognizer: UIGestureRecognizer {
        var onTouch: (_ down: Bool) -> Void = { _ in }
        private var down: Set<UITouch> = []
        private var told = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            let first = down.isEmpty
            down.formUnion(touches)
            tell(first && down.count == 1)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches) }

        override func reset() {
            super.reset()
            down = []
            tell(false)
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }

        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        private func lifted(_ touches: Set<UITouch>) {
            guard !down.isEmpty else { return }
            down.subtract(touches)
            guard down.isEmpty else { return }
            state = .failed
            tell(false)
        }

        private func tell(_ touched: Bool) {
            guard touched != told else { return }
            told = touched
            onTouch(touched)
        }
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let recognizer = Recognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.onTouch = onTouch
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) {
        recognizer.onTouch = onTouch
    }
}
