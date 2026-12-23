import ObjectiveC
import UIKit

/// A probe, never to be merged: logs each touch as UIKit delivers it, and how late.
enum TapProbe {
    @MainActor static func start() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.tapProbeSend(_:)))
        else { return }
        method_exchangeImplementations(old, new)
    }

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
        tapProbeSend(event)
        for touch in event.allTouches ?? [] where touch.phase == .ended || touch.phase == .cancelled {
            let states = (touch.gestureRecognizers ?? []).map {
                "\(String(describing: type(of: $0)).prefix(48))=\($0.state.rawValue)"
            }
            TapProbe.say("recognizers " + states.joined(separator: " "))
        }
    }
}
