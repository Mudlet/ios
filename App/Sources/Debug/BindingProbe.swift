#if DEBUG
    import UIKit
    import UIKit.UIGestureRecognizerSubclass

    /// A probe, never to merge: how often a press runs a binding, and what of the key the app saw, by the Mac's clock
    enum BindingProbe {
        nonisolated(unsafe) static var path: String?

        static func log(_ text: String) {
            guard let path else { return }
            let line = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + text + "\n"
            guard let file = FileHandle(forWritingAtPath: path) else { return }
            file.seekToEndOfFile()
            file.write(Data(line.utf8))
            try? file.close()
        }

        /// The keys a public recognizer is told of
        final class Spy: UIGestureRecognizer {
            override func shouldReceive(_ event: UIEvent) -> Bool {
                if let keys = event as? UIPressesEvent { log("spy asked \(told(keys))") }
                return true
            }
            override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) { log("spy began") }
            override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { log("spy ended") }
            override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { log("spy cancelled") }
        }

        static func told(_ event: UIPressesEvent) -> String {
            MainActor.assumeIsolated {
                event.allPresses.map {
                    "\($0.key?.keyCode.rawValue ?? -1)/\($0.phase.rawValue) at \(String(format: "%.3f", $0.timestamp))"
                }.joined(separator: ",")
            }
        }

        @MainActor static func start() {
            guard path == nil, let to = UserDefaults.standard.string(forKey: "bindingProbe") else { return }
            path = to
            let selector = NSSelectorFromString("sendEvent:")
            guard let method = class_getInstanceMethod(UIApplication.self, selector) else { return }
            typealias Send = @convention(c) (AnyObject, Selector, UnsafeRawPointer?) -> Void
            let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
            let block: @convention(block) (AnyObject, UnsafeRawPointer?) -> Void = { app, event in
                if let event {
                    let it = Unmanaged<UIEvent>.fromOpaque(event).takeUnretainedValue()
                    if let keys = it as? UIPressesEvent { log("event \(told(keys))") }
                }
                original(app, selector, event)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }

        @MainActor static func spy(on window: UIWindow?) {
            guard path != nil, let window, !(window.gestureRecognizers ?? []).contains(where: { $0 is Spy }) else {
                return
            }
            let spy = Spy()
            spy.cancelsTouchesInView = false
            spy.allowedPressTypes =
                (0...7).map { NSNumber(value: $0) } + [30, 31, 2040, 2041].map { NSNumber(value: $0) }
            window.addGestureRecognizer(spy)
        }
    }
#endif
