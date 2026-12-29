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

        @MainActor private static var window: UIWindow? {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        }

        /// UIKit asked itself, for the window's own choice where there is no item
        @MainActor static func updateFocus(to item: (any UIFocusItem)?) {
            guard let window, let system = UIFocusSystem.focusSystem(for: window) else { return log("no system") }
            if let item { system.requestFocusUpdate(to: item) } else { system.requestFocusUpdate(to: window) }
            system.updateFocusIfNeeded()
        }

        /// What can take the focus and is as large as `size`, by UIKit's own look
        @MainActor static func items(size: CGSize, log told: Bool) -> [any UIFocusItem] {
            guard let window else { return [] }
            var found: [any UIFocusItem] = []
            var seen = 0
            func look(_ container: any UIFocusItemContainer, _ depth: Int) {
                guard depth < 30, seen < 400 else { return }
                for item in container.focusItems(in: container.coordinateSpace.bounds) {
                    seen += 1
                    let large = abs(item.frame.width - size.width) < 2 && abs(item.frame.height - size.height) < 2
                    let kind = "\(type(of: item))"
                    if told, large || kind.contains("Focusable") || item.canBecomeFocused {
                        log("item \(depth) \(kind) \(item.frame) can=\(item.canBecomeFocused)")
                    }
                    if item.canBecomeFocused, large { found.append(item) }
                    if let inner = item.focusItemContainer { look(inner, depth + 1) }
                }
            }
            if let container = window.focusItemContainer { look(container, 0) } else { log("no container") }
            if told { log("seen \(seen), found \(found.count) of \(size)") }
            return found
        }

        /// Takes the keys by UIKit alone, from where SwiftUI's request may have the focus go on
        final class Bridge: UIView {
            var focusable = true
            override var canBecomeFirstResponder: Bool { true }
            override var canBecomeFocused: Bool { focusable }
            override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
                log("bridge press \(presses.map { $0.key?.keyCode.rawValue ?? -1 })")
                super.pressesBegan(presses, with: event)
            }
        }

        @MainActor static func bridge(in view: UIView?, focusable: Bool) -> Bridge? {
            guard let view else { return nil }
            view.isUserInteractionEnabled = true
            let bridge = view.subviews.compactMap { $0 as? Bridge }.first ?? Bridge(frame: view.bounds)
            bridge.focusable = focusable
            if bridge.superview == nil { view.addSubview(bridge) }
            return bridge
        }

        /// The nearest view above `view` that says it can have the keys
        @MainActor static func hosting(_ view: UIView?) -> UIView? {
            var next = view?.superview
            while let now = next, !now.canBecomeFirstResponder { next = now.superview }
            return next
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
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let item = scene?.focusSystem?.focusedItem.map { "\(type(of: $0))" } ?? "nil"
            return "none system=\(scene?.focusSystem != nil) item=\(item)"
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
