#if DEBUG
    import GameController
    import ObjectiveC
    import SwiftUI
    import UIKit

    /// A probe, never to be merged: logs each hardware key as UIKit first has it, what action comes of it, and the
    /// keyboard coming and going, into a file on the simulator's host, as a sheet hides any label of the app's from the test
    @MainActor
    enum KeyProbe {
        static let on = UserDefaults.standard.bool(forKey: "keyProbe")
        static let path = "/tmp/mudlet-key-probe.log"

        /// Help's key: the one named with -helpKey, or Command-?
        static var helpKey: KeyboardShortcut {
            switch UserDefaults.standard.string(forKey: "helpKey") {
            case "shift-command-h": KeyboardShortcut("h", modifiers: [.command, .shift])
            case "command-slash": KeyboardShortcut("/", modifiers: .command)
            default: KeyboardShortcut("?", modifiers: .command)
            }
        }

        private static var stalled = false

        static func note(_ entry: String) {
            guard on else { return }
            let line = Data(String(format: "%.3f %@\n", Date().timeIntervalSince1970, entry).utf8)
            if let file = FileHandle(forWritingAtPath: path) {
                file.seekToEndOfFile()
                file.write(line)
                try? file.close()
            } else {
                FileManager.default.createFile(atPath: path, contents: line)
            }
        }

        static func start() {
            guard on else { return }
            try? FileManager.default.removeItem(atPath: path)
            note("start, \(state())")
            for type in [UIApplication.self, UIWindow.self] as [AnyClass] { watch(type) }
            exchange(#selector(UIApplication.sendEvent(_:)), #selector(UIApplication.keyProbeSend(_:)))
            exchange(
                #selector(UIApplication.sendAction(_:to:from:for:)),
                #selector(UIApplication.keyProbeAct(_:to:from:for:)))
            for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated {
                        note("\(name.rawValue), \(state())")
                        follow()
                    }
                }
            }
            follow()
            for name in [
                UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
                UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification,
                UITextField.textDidChangeNotification,
            ] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                    let text = name.rawValue
                    MainActor.assumeIsolated { note(text) }
                }
            }
            // A main thread that hangs as the on-screen keyboard goes, as one did in run 51932106976
            let stall = UserDefaults.standard.double(forKey: "keyStall")
            if stall > 0 {
                NotificationCenter.default.addObserver(
                    forName: UIResponder.keyboardWillHideNotification, object: nil, queue: nil
                ) { _ in
                    MainActor.assumeIsolated {
                        guard !stalled else { return }
                        stalled = true
                        note("stalls")
                        Thread.sleep(forTimeInterval: stall)
                        note("goes on")
                    }
                }
            }
            if UserDefaults.standard.bool(forKey: "keyKeep") {
                Task {
                    while !Task.isCancelled {
                        attach()
                        try? await Task.sleep(for: .milliseconds(200))
                    }
                }
            }
            Task {
                var last = ""
                while !Task.isCancelled {
                    let now = state()
                    if now != last { note("now \(now)") }
                    last = now
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }

        /// Every key the simulator's keyboard has, before UIKit makes anything of it
        private static func follow() {
            GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { _, _, code, pressed in
                let entry = "hid \(code.rawValue) \(pressed ? "down" : "up")"
                DispatchQueue.main.async { MainActor.assumeIsolated { note(entry) } }
            }
        }

        private static let kit = dlopen(
            "/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW)

        private static func attach() {
            typealias Attach = @convention(c) (Bool, UInt32) -> Void
            guard let kit, let found = dlsym(kit, "GSEventSetHardwareKeyboardAttached") else {
                return note("cannot attach")
            }
            unsafeBitCast(found, to: Attach.self)(true, 0)
        }

        private static func state() -> String {
            typealias Attached = @convention(c) () -> Bool
            var attached = "unknown"
            if let kit, let found = dlsym(kit, "GSEventIsHardwareKeyboardAttached") {
                attached = "\(unsafeBitCast(found, to: Attached.self)())"
            }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let focus = scenes.first?.focusSystem != nil
            return
                "UIKit's keyboard \(attached), GameController's \(GCKeyboard.coalesced != nil), focus system \(focus)"
        }

        /// UIKit's first methods of a key event, which it makes key commands and presses of. Not the main actor's, as
        /// UIKit may call them on another thread
        nonisolated private static func watch(_ type: AnyClass) {
            var count: UInt32 = 0
            guard let methods = class_copyMethodList(type, &count) else { return }
            defer { free(methods) }
            for method in UnsafeBufferPointer(start: methods, count: Int(count)) {
                let selector = method_getName(method)
                let name = NSStringFromSelector(selector)
                guard name.lowercased().contains("handlekeyuievent"), let raw = method_getTypeEncoding(method) else {
                    continue
                }
                let encoding = String(cString: raw)
                guard encoding.hasPrefix("v"), encoding.hasSuffix("0:8@16") else {
                    say("unwatched \(type) \(name) \(encoding)")
                    continue
                }
                typealias Call = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
                let call = unsafeBitCast(method_getImplementation(method), to: Call.self)
                let block: @convention(block) (AnyObject, AnyObject?) -> Void = { target, event in
                    say("event \(describe(event)) \(name)")
                    call(target, selector, event)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
                say("watching \(type) \(name)")
            }
        }

        nonisolated private static func say(_ entry: String) {
            if Thread.isMainThread {
                MainActor.assumeIsolated { note(entry) }
            } else {
                DispatchQueue.main.async { note(entry + " (off the main thread)") }
            }
        }

        nonisolated private static func describe(_ event: AnyObject?) -> String {
            guard let event = event as? NSObject else { return "none" }
            func number(_ name: String) -> Int? {
                guard event.responds(to: NSSelectorFromString(name)) else { return nil }
                return (event.value(forKey: name) as? NSNumber)?.intValue
            }
            guard let code = number("_keyCode"), let down = number("_isKeyDown") else {
                return "unread \(event.description.prefix(200))"
            }
            return "\(code) \(down == 1 ? "down" : "up") flags \(number("_modifierFlags") ?? -1)"
        }

        private static func exchange(_ old: Selector, _ new: Selector) {
            guard let from = class_getInstanceMethod(UIApplication.self, old),
                let to = class_getInstanceMethod(UIApplication.self, new)
            else { return note("no \(old)") }
            method_exchangeImplementations(from, to)
        }
    }

    extension UIApplication {
        @objc fileprivate func keyProbeSend(_ event: UIEvent) {
            if let presses = event as? UIPressesEvent {
                for press in presses.allPresses where press.phase == .began || press.phase == .cancelled {
                    let key = press.key.map { "\($0.keyCode.rawValue) down flags \($0.modifierFlags.rawValue)" }
                    KeyProbe.note("press \(key ?? "none") phase \(press.phase.rawValue)")
                }
            }
            keyProbeSend(event)
        }

        @objc fileprivate func keyProbeAct(_ action: Selector, to target: Any?, from sender: Any?, for event: UIEvent?)
            -> Bool
        {
            let done = keyProbeAct(action, to: target, from: sender, for: event)
            KeyProbe.note(
                "action \(action) to \(target.map { String(describing: type(of: $0)).prefix(60) } ?? "nil"): \(done)")
            return done
        }
    }
#endif
