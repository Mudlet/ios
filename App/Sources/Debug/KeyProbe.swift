#if DEBUG
    import GameController
    import UIKit

    /// A probe, never to merge: what of a key reached the app, in a file the UI test reads
    enum KeyProbe {
        nonisolated(unsafe) static var path: String?
        nonisolated(unsafe) static var began = Date()
        nonisolated(unsafe) static var fieldOn = false
        static let way = UserDefaults.standard.string(forKey: "caretWay") ?? "main"

        static func log(_ text: String) {
            guard let path else { return }
            let line = String(format: "%.3f ", Date().timeIntervalSince(began)) + text + "; "
            if let file = FileHandle(forWritingAtPath: path) {
                file.seekToEndOfFile()
                file.write(Data(line.utf8))
                try? file.close()
            } else {
                try? Data(line.utf8).write(to: URL(fileURLWithPath: path))
            }
        }

        /// Who has the keys as UIKit sees it
        @MainActor static var first: String {
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                for window in scene.windows {
                    if let found = responder(in: window) {
                        let item = scene.focusSystem?.focusedItem.map { "\(type(of: $0))" } ?? "nil"
                        return "\(type(of: found)) system=\(scene.focusSystem != nil) item=\(item)"
                    }
                }
            }
            return "none"
        }

        @MainActor private static func responder(in view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for child in view.subviews { if let found = responder(in: child) { return found } }
            return nil
        }

        @MainActor
        static func start() {
            guard let to = UserDefaults.standard.string(forKey: "keyProbe") else { return }
            path = to
            for name in ["sendEvent:", "handleKeyUIEvent:", "_handleKeyUIEvent:", "handleKeyHIDEvent:"] {
                let selector = NSSelectorFromString(name)
                guard let method = class_getInstanceMethod(UIApplication.self, selector) else {
                    log("no \(name)")
                    continue
                }
                typealias Send = @convention(c) (AnyObject, Selector, UnsafeRawPointer?) -> Void
                let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
                let block: @convention(block) (AnyObject, UnsafeRawPointer?) -> Void = { app, event in
                    if name == "handleKeyHIDEvent:" {
                        log(name)
                    } else if let event {
                        let it = Unmanaged<UIEvent>.fromOpaque(event).takeUnretainedValue()
                        if let presses = it as? UIPressesEvent {
                            MainActor.assumeIsolated {
                                let keys = presses.allPresses.map {
                                    "\($0.key?.keyCode.rawValue ?? -1)/\($0.phase.rawValue)"
                                }
                                log("\(name) \(keys)")
                            }
                        }
                    }
                    original(app, selector, event)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            }
            let center = NotificationCenter.default
            for (name, what) in [
                (Notification.Name.GCKeyboardDidConnect, "connect"), (.GCKeyboardDidDisconnect, "disconnect"),
                (UITextField.textDidBeginEditingNotification, "field on"),
                (UITextField.textDidEndEditingNotification, "field off"),
            ] {
                center.addObserver(forName: name, object: nil, queue: nil) { _ in
                    if what == "field on" { fieldOn = true }
                    log(what)
                }
            }
        }
    }
#endif
