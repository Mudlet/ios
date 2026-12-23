import ObjectiveC
import UIKit

/// A probe, never to be merged: each touch as UIKit gives it to the app, and at a cancelled one the call stack, which
/// has `_cancelTouchesOrPresses` in it where something in the app cancelled it. Where iOS did, its own log says why.
enum TapProbe {
    static func say(_ text: String) { NSLog("%@", "TAPPROBE " + text) }

    @MainActor static func start() {
        if let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.tapProbeSend(_:)))
        {
            method_exchangeImplementations(old, new)
        }
        hookAppCancel()
        say("start, forced: \(UserDefaults.standard.string(forKey: "tapProbeForce") ?? "none")")
    }

    static func stack(_ of: String) {
        say("stack of \(of), \(Thread.isMainThread ? "main" : "another") thread")
        for line in Thread.callStackSymbols.prefix(45) { say("  " + line) }
    }

    private static func hookAppCancel() {
        let selector = NSSelectorFromString("_cancelAllTouches")
        guard let method = class_getInstanceMethod(UIApplication.self, selector) else { return say("no \(selector)") }
        typealias Old = @convention(c) (AnyObject, Selector) -> Int
        let old = unsafeBitCast(method_getImplementation(method), to: Old.self)
        let block: @convention(block) (AnyObject) -> Int = { me in
            stack("appCancel")
            return old(me, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        say("hooked \(selector)")
    }
}

extension UIApplication {
    @objc func tapProbeSend(_ event: UIEvent) {
        let late = Int((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000)
        for touch in event.allTouches ?? [] {
            let at = touch.location(in: nil)
            let on = touch.view.map { String(describing: type(of: $0)).prefix(40) } ?? "none"
            TapProbe.say("\(touch.phase.rawValue) at \(Int(at.x)),\(Int(at.y)) late \(late)ms on \(on)")
            if touch.phase == .began, UserDefaults.standard.string(forKey: "tapProbeForce") == "app" {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    let cancel = NSSelectorFromString("_cancelAllTouches")
                    guard UIApplication.shared.responds(to: cancel) else { return TapProbe.say("cannot force") }
                    TapProbe.say("forcing a cancel in the app")
                    _ = UIApplication.shared.perform(cancel)
                }
            }
            if touch.phase == .cancelled {
                TapProbe.say("CANCELLED, its view \(touch.view?.window == nil ? "out of" : "in") a window")
                TapProbe.stack("cancelled")
            }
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
