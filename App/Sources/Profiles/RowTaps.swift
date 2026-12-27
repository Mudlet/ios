import OSLog
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

private let tapLog = Logger(subsystem: "org.mudlet.mudlet", category: "TapProbe")

func tapProbe(_ said: String) {
    tapLog.notice("\(said, privacy: .public)")
}

extension UIApplication {
    static func watchEventsForProbe() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.probeSendEvent(_:)))
        else { return }
        method_exchangeImplementations(old, new)
        tapProbe("watching")
    }

    @objc func probeSendEvent(_ event: UIEvent) {
        for touch in event.allTouches ?? [] {
            let at = touch.location(in: nil)
            let late = ProcessInfo.processInfo.systemUptime - touch.timestamp
            let what =
                "phase \(touch.phase.rawValue) at \(at.x),\(at.y) late \(late) window \(touch.window.map { String(describing: type(of: $0)) } ?? "none") view \(touch.view.map { String(describing: type(of: $0)) } ?? "none")"
            tapProbe("event \(what)")
        }
        probeSendEvent(event)
        for touch in event.allTouches ?? [] where touch.phase == .ended || touch.phase == .cancelled {
            let all = (touch.gestureRecognizers ?? []).map { "\(type(of: $0)):\($0.state.rawValue)" }.joined(
                separator: " ")
            tapProbe("after \(all)")
        }
    }
}

/// Keeps what is no tap on a row from being taken for one, in the start screen's lists, where it would connect a game
/// nobody asked for:
/// - A tap on a small button at a row's end, in a list with a search. On an iPad the tap that ends a search with
///   nothing typed runs the small button's action and then, some 5 to 25 ms later, that of the row's main button
///   (`rowButtonLabel`), as the list still takes the tap for the whole cell's.
/// - A swipe that comes all at once, as an app too busy to follow the finger gets it, just after a start say: iOS runs
///   the row's action too, or alone (`FingerJumps`).
@MainActor
final class RowTaps {
    private enum Taker {
        case smallButton
        case jump
    }

    /// Until its wait ends, the tap is not a row's
    private var taken: (by: Taker, wait: Task<Void, Never>)?

    /// Runs what the small button does, or the row's end beside it (`rowEndTarget`)
    func onEnd(_ action: () -> Void) {
        action()
        take(by: .smallButton)
    }

    /// Runs what a row does, unless its tap was none of a row's: any row's, as the eye's own row goes from under the tap
    /// and another takes its place
    func onRow(_ action: () -> Void) {
        tapProbe("onRow taken \(String(describing: self.taken?.by))")
        if taken == nil { action() }
        tapProbe("onRow over")
    }

    /// The finger that lifts was a swipe's that came all at once
    fileprivate func jumped() {
        tapProbe("jumped")
        take(by: .jump)
    }

    /// A finger comes down, whose tap is a new one: a player who scrolls and taps at once means the tap. Not yet, as a
    /// busy app gets the next touch before the row has had the last. Nor after a small button's, for the same reason: its
    /// second tap is likelier than one on a row.
    fileprivate func touched() {
        if taken?.by == .jump { take(by: .jump, for: .milliseconds(50)) }
    }

    private func take(by taker: Taker, for time: Duration = .milliseconds(300)) {
        taken?.wait.cancel()
        // Well after the row's action. Slept rather than read off a clock, as a main thread held up, by the sheet the
        // button opens say, holds up this as well as the row's action, which waits before it
        let wait = Task {
            try? await Task.sleep(for: time)
            // Asked for here, as another tap may come once the sleep is over
            if !Task.isCancelled { taken = nil }
        }
        taken = (taker, wait)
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
        let jumps: FingerJumps

        init(taps: RowTaps) {
            jumps = FingerJumps(taps: taps)
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        // On the window, as a list's own recognizers are of UIKit's making, and SwiftUI may make the list anew
        override func didMoveToWindow() {
            super.didMoveToWindow()
            jumps.view?.removeGestureRecognizer(jumps)
            window?.addGestureRecognizer(jumps)
            tapProbe("jumps on \(self.window == nil ? "none" : "window")")
        }
    }

    func makeUIView(context: Context) -> Place { Place(taps: taps) }

    func updateUIView(_ view: Place, context: Context) {}
}

/// Watches for a finger that is at once somewhere else, recognizing nothing and holding nothing up. iOS takes one gone
/// 10 points for a scroll or a swipe, but looks only as it moves: one that came down and lifted elsewhere, with no move
/// between or a single one, can be a tap to the button under both. Not how far it went in all: an unsteady finger that
/// slides on a button, and lifts on it, presses it.
private final class FingerJumps: UIGestureRecognizer {
    private static let jump = 20.0

    private let taps: RowTaps
    /// Where each finger on the window was last
    private var places: [UITouch: CGPoint] = [:]
    private var jumped: Set<UITouch> = []

    init(taps: RowTaps) {
        self.taps = taps
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        tapProbe("jumps touchesBegan \(touches.map { $0.location(in: nil) })");
        for touch in touches { places[touch] = touch.location(in: nil) }
        taps.touched()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        tapProbe("jumps touchesMoved \(touches.map { $0.location(in: nil) })"); follow(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        tapProbe("jumps touchesEnded \(touches.map { $0.location(in: nil) })");
        follow(touches)
        // Before the list and its buttons have the lift, as a window's recognizers do
        if !jumped.isDisjoint(with: touches) { taps.jumped() }
        lifted(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        tapProbe("jumps touchesCancelled \(touches.map { $0.location(in: nil) })"); lifted(touches)
    }

    override func reset() {
        super.reset()
        places = [:]
        jumped = []
    }

    // The swipe itself would end it, before the finger lifts
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    private func follow(_ touches: Set<UITouch>) {
        // A mouse's click that slides scrolls and swipes nothing, and is a click where it lifts
        for touch in touches where touch.type != .indirectPointer {
            guard let last = places[touch] else { continue }
            let at = touch.location(in: nil)
            if hypot(at.x - last.x, at.y - last.y) > Self.jump { jumped.insert(touch) }
            places[touch] = at
        }
    }

    private func lifted(_ touches: Set<UITouch>) {
        for touch in touches {
            places[touch] = nil
            jumped.remove(touch)
        }
        // Only with the last, as it is given none that come before that
        if places.isEmpty { state = .failed }
    }
}
