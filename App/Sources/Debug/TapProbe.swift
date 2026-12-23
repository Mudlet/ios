import ObjectiveC
import UIKit

/// A probe, never to be merged: logs each touch as UIKit delivers it, and how late.
enum TapProbe {
    nonisolated(unsafe) static var down = false
    @MainActor static func start() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.tapProbeSend(_:)))
        else { return }
        method_exchangeImplementations(old, new)
    }

    /// What the list does while a finger is down, or just after
    static func note(_ text: String) { if down { say(text) } }

    static func say(_ text: String) { NSLog("%@", "TAPPROBE " + text) }
}

extension UIApplication {
    @objc func tapProbeSend(_ event: UIEvent) {
        let late = Int((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000)
        let flags = event.modifierFlags.rawValue
        for touch in event.allTouches ?? [] {
            let at = touch.location(in: nil)
            let on = touch.view.map { String(describing: type(of: $0)) } ?? "none"
            TapProbe.say(
                "\(touch.phase.rawValue) at \(Int(at.x)),\(Int(at.y)) late \(late)ms flags \(flags) on \(on)")
        }
        for touch in event.allTouches ?? [] where touch.phase != .moved && touch.phase != .stationary {
            var above = touch.view
            while let view = above, !(view is UIScrollView) { above = view.superview }
            if let scroll = above as? UIScrollView {
                TapProbe.say(
                    "scroll view at \(Int(scroll.contentOffset.x)) tracking \(scroll.isTracking) dragging "
                        + "\(scroll.isDragging) slowing \(scroll.isDecelerating) pan \(scroll.panGestureRecognizer.state.rawValue)"
                )
            }
        }
        for touch in event.allTouches ?? [] {
            if touch.phase == .began {
                let names = (touch.gestureRecognizers ?? []).map { String(describing: type(of: $0)) }
                TapProbe.say("began with \(names.count) recognizers")
                TapProbe.down = true
            }
            if touch.phase == .cancelled {
                let inWindow = touch.view?.window != nil
                TapProbe.say("CANCELLED, its view \(inWindow ? "in" : "out of") a window, taps \(touch.tapCount)")
                for line in Thread.callStackSymbols.prefix(40) { TapProbe.say("  " + line) }
            }
        }
        tapProbeSend(event)
        for touch in event.allTouches ?? [] where touch.phase == .began { TouchCanceller.cancel(touch) }
        for touch in event.allTouches ?? [] where touch.phase == .began {
            for recognizer in touch.gestureRecognizers ?? [] {
                let on = recognizer.view.map { String(describing: type(of: $0)).prefix(40) } ?? "none"
                TapProbe.say("  on \(on): \(String(describing: type(of: recognizer)).prefix(60))")
            }
        }
        for touch in event.allTouches ?? [] where touch.phase == .ended || touch.phase == .cancelled {
            let states = (touch.gestureRecognizers ?? []).map {
                "\(String(describing: type(of: $0)).prefix(48))=\($0.state.rawValue)"
            }
            TapProbe.say("recognizers " + states.joined(separator: " "))
        }
    }
}
