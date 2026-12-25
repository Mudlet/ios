import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Keeps what is no tap on a row from being taken for one, in the start screen's lists, where it would connect a game
/// nobody asked for:
/// - A tap on a small button at a row's end, in a list with a search. On an iPad the tap that ends a search with
///   nothing typed runs the small button's action and then, some 5 to 25 ms later, that of the row's main button
///   (`rowButtonLabel`), as the list still takes the tap for the whole cell's.
/// - A swipe that comes all at once, as an app too busy to follow the finger gets it, just after a start say: iOS runs
///   the row's action too, or alone (`FingerTravel`).
@MainActor
final class RowTaps {
    /// Until it ends, the tap is not a row's
    private var taken: Task<Void, Never>?

    /// Runs what the small button does, or the row's end beside it (`rowEndTarget`)
    func onEnd(_ action: () -> Void) {
        action()
        take()
    }

    /// Runs what a row does, unless its tap was none of a row's: any row's, as the eye's own row goes from under the tap
    /// and another takes its place
    func onRow(_ action: () -> Void) {
        if taken == nil { action() }
    }

    fileprivate func take() {
        taken?.cancel()
        // Well after the row's action. Slept rather than read off a clock, as a main thread held up, by the sheet the
        // button opens say, holds up this as well as the row's action, which waits before it
        taken = Task {
            try? await Task.sleep(for: .milliseconds(300))
            // Asked for here, as another tap may come once the sleep is over
            if !Task.isCancelled { taken = nil }
        }
    }

    /// A finger comes down: what it does is a new tap's
    fileprivate func touched() {
        taken?.cancel()
        taken = nil
    }
}

extension View {
    /// Tells `taps` of the fingers on the window of this view
    func rowTouches(_ taps: RowTaps) -> some View {
        background(RowTouches(taps: taps).accessibilityHidden(true))
    }
}

private struct RowTouches: UIViewRepresentable {
    let taps: RowTaps

    final class Place: UIView {
        let travel: FingerTravel

        init(taps: RowTaps) {
            travel = FingerTravel(taps: taps)
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        // On the window, as a list's own recognizers are of UIKit's making, and SwiftUI may make the list anew
        override func didMoveToWindow() {
            super.didMoveToWindow()
            travel.view?.removeGestureRecognizer(travel)
            window?.addGestureRecognizer(travel)
        }
    }

    func makeUIView(context: Context) -> Place { Place(taps: taps) }

    func updateUIView(_ view: Place, context: Context) {}
}

/// Watches how far a finger goes, recognizing nothing and holding nothing up. One that went further than a tap's does
/// is no tap: iOS takes 10 points for a scroll or a swipe, but looks only as the finger moves, and one that came down
/// and lifted elsewhere with no move between is to a button a tap within it.
private final class FingerTravel: UIGestureRecognizer {
    private static let tap = 20.0

    private let taps: RowTaps
    private var finger: UITouch?
    private var start = CGPoint.zero
    private var travelled = false

    init(taps: RowTaps) {
        self.taps = taps
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first else { return }
        finger = touch
        start = touch.location(in: nil)
        travelled = false
        taps.touched()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { follow(touches) }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        follow(touches)
        guard let finger, touches.contains(finger) else { return }
        // Before the list and its buttons have the lift, as a window's recognizers do
        if travelled { taps.take() }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) { state = .failed }
    }

    override func reset() {
        super.reset()
        finger = nil
    }

    // The swipe itself would end it, before the finger lifts
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    private func follow(_ touches: Set<UITouch>) {
        guard let finger, touches.contains(finger) else { return }
        let at = finger.location(in: nil)
        if hypot(at.x - start.x, at.y - start.y) > Self.tap { travelled = true }
    }
}
