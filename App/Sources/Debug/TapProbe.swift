import ObjectiveC
import UIKit

/// A probe, never to be merged: each touch as UIKit gives it to the app, the raw input event it came from, and at a
/// cancelled one the call stack. A cancel among the raw events (HID, mask 128) came from outside the app; one UIKit
/// gives the app without it was made in the app, and `appCancel` says by whom.
enum TapProbe {
    static func say(_ text: String) { NSLog("%@", "TAPPROBE " + text) }

    @MainActor static func start() {
        if let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.tapProbeSend(_:)))
        {
            method_exchangeImplementations(old, new)
        }
        hookRawEvents("UIEventFetcher", "_receiveHIDEvent:")
        hookRawEvents("UIApplication", "_enqueueHIDEvent:")
        hookAppCancel()
        listCancels(UIApplication.self)
        listCancels(UIWindow.self)
        say("start, forced: \(UserDefaults.standard.string(forKey: "tapProbeForce") ?? "none")")
    }

    static func stack(_ of: String) {
        say("stack of \(of), \(Thread.isMainThread ? "main" : "another") thread")
        for line in Thread.callStackSymbols.prefix(45) { say("  " + line) }
    }

    private static func listCancels(_ type: AnyClass) {
        var count: UInt32 = 0
        guard let methods = class_copyMethodList(type, &count) else { return }
        defer { free(methods) }
        for index in 0..<Int(count) {
            let name = NSStringFromSelector(method_getName(methods[index]))
            if name.lowercased().contains("cancel"), name.lowercased().contains("touch") { say("\(type) has \(name)") }
        }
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

    /// Returns what the method did in the same register, whether it gives a BOOL or nothing
    private static func hookRawEvents(_ type: String, _ name: String) {
        let selector = NSSelectorFromString(name)
        guard let found = NSClassFromString(type), let method = class_getInstanceMethod(found, selector) else {
            return say("no \(type) \(name)")
        }
        typealias Old = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Int
        let old = unsafeBitCast(method_getImplementation(method), to: Old.self)
        let block: @convention(block) (AnyObject, UnsafeMutableRawPointer?) -> Int = { me, event in
            if let event { RawEvent.say(event, at: name) }
            return old(me, selector, event)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        say("hooked \(type) \(name)")
    }
}

/// IOKit's reading of an input event, looked up by name, as iOS has no header for it
private enum RawEvent {
    typealias GetType = @convention(c) (UnsafeMutableRawPointer) -> UInt32
    typealias GetInteger = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Int
    typealias GetSender = @convention(c) (UnsafeMutableRawPointer) -> UInt64

    static func find<T>(_ name: String, _ type: T.Type) -> T? {
        guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(found, to: type)
    }

    static func say(_ event: UnsafeMutableRawPointer, at place: String) {
        guard let type = find("IOHIDEventGetType", GetType.self)?(event),
            let integer = find("IOHIDEventGetIntegerValue", GetInteger.self)
        else { return TapProbe.say("HID \(place): no IOKit") }
        // kIOHIDEventTypeDigitizer, whose fields 7, 8 and 9 are the event mask (128 is cancel), in range and touching
        let digitizer: UInt32 = 11
        guard type == digitizer else { return TapProbe.say("HID \(place): type \(type)") }
        let mask = integer(event, digitizer << 16 | 7)
        let sender = find("IOHIDEventGetSenderID", GetSender.self)?(event) ?? 0
        TapProbe.say(
            "HID \(place): mask \(mask) range \(integer(event, digitizer << 16 | 8)) touch "
                + "\(integer(event, digitizer << 16 | 9)) sender \(String(sender, radix: 16))")
        guard mask & 128 != 0 else { return }
        let whole = Unmanaged<CFTypeRef>.fromOpaque(event).takeUnretainedValue()
        TapProbe.say("HID CANCEL \(CFCopyDescription(whole) as String? ?? "")")
        TapProbe.stack("HID cancel")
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
