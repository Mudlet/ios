import UIKit

#if DEBUG
    import ObjectiveC
    import SwiftUI
    import UIKit

    // Probe, not for main: what each hardware key reaches, and which of the candidate fixes makes it act. The log is a
    // file on the simulator's host, as a sheet hides any label of the app's from the test
    @MainActor
    enum KeyProbe {
        static let on = UserDefaults.standard.bool(forKey: "keyProbe")
        /// m: menu items never disabled; b: the menu rebuilt as what it shows changes; t: a view of each screen takes
        /// the keys while nothing has them; f: the system's Find menu removed
        static let fixes = UserDefaults.standard.string(forKey: "keyFix") ?? ""
        static let path = "/tmp/mudlet-key-probe.log"
        private static var lastMenu = ""

        static func fix(_ name: Character) -> Bool { fixes.contains(name) }

        static func note(_ entry: String) {
            guard on else { return }
            let at = String(format: "%.2f", ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 1000))
            let line = Data((at + " " + entry + "\n").utf8)
            if let file = FileHandle(forWritingAtPath: path) {
                file.seekToEndOfFile()
                file.write(line)
                try? file.close()
            } else {
                FileManager.default.createFile(atPath: path, contents: line)
            }
        }

        static func menuBody(game: Bool, about: Bool, blocked: Bool) {
            guard on else { return }
            let now = "game \(game) about \(about) blocked \(blocked)"
            guard now != lastMenu else { return }
            lastMenu = now
            note("menu body: \(now)")
            if fix("b") {
                DispatchQueue.main.async { UIMenuSystem.main.setNeedsRebuild() }
            }
        }

        static func install() {
            guard on else { return }
            try? FileManager.default.removeItem(atPath: path)
            note("fixes '\(fixes)'")
            watchKeyEvents()
            swap(
                UIApplication.self, #selector(UIApplication.sendEvent(_:)), #selector(UIApplication.probeSendEvent(_:)))
            swap(
                UIApplication.self, #selector(UIApplication.sendAction(_:to:from:for:)),
                #selector(UIApplication.probeSendAction(_:to:from:for:)))
            swap(
                UIApplication.self, #selector(UIApplication.buildMenu(with:)),
                #selector(UIApplication.probeBuildMenu(with:)))
            DispatchQueue.main.async { watchDelegateMenu() }
            swap(
                UIViewController.self, #selector(UIViewController.viewDidAppear(_:)),
                #selector(UIViewController.probeViewDidAppear(_:)))
        }

        private static func menuAfterSwiftUI(_ builder: any UIMenuBuilder) {
            if fix("y") {
                builder.replaceChildren(ofMenu: .help) { items in
                    items.filter {
                        !(($0 as? UICommand).map { String(describing: $0.action) } ?? "").contains("showHelp")
                    }
                }
            }
            var found: [String] = []
            @MainActor func walk(_ menu: UIMenu) {
                for child in menu.children {
                    if let inner = child as? UIMenu {
                        walk(inner)
                    } else if let command = child as? UIKeyCommand {
                        found.append(
                            "\(command.title)=\(keys(command)) \(String(describing: command.action)) in \(menu.identifier.rawValue)"
                        )
                    }
                }
            }
            if let root = builder.menu(for: .root) { walk(root) }
            let wanted = found.filter { line in
                ["\"?\"", "\"/\"", "\"k\"", "\"!\"", "elp"].contains { line.contains($0) }
            }
            note("menu after SwiftUI, \(found.count) keys: \(wanted.joined(separator: " ; "))")
        }

        /// SwiftUI's own app delegate adds the app's commands: the menu after it, and with y, iOS's Help command out of it
        private static func watchDelegateMenu() {
            guard let delegate = UIApplication.shared.delegate else { return note("no delegate") }
            let type: AnyClass = Swift.type(of: delegate as AnyObject)
            let selector = #selector(UIResponder.buildMenu(with:))
            note("delegate \(type), builds menus \(class_getInstanceMethod(type, selector) != nil)")
            guard let method = class_getInstanceMethod(type, selector) else { return }
            typealias Call = @convention(c) (AnyObject, Selector, AnyObject) -> Void
            let call = unsafeBitCast(method_getImplementation(method), to: Call.self)
            let block: @convention(block) (AnyObject, AnyObject) -> Void = { target, builder in
                call(target, selector, builder)
                if let builder = builder as? any UIMenuBuilder { menuAfterSwiftUI(builder) }
            }
            // Its own, should the class only inherit the method
            class_replaceMethod(type, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
            UIMenuSystem.main.setNeedsRebuild()
            if fix("s") {
                let help: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in note("showHelp: called") }
                let added = class_addMethod(
                    UIApplication.self, NSSelectorFromString("showHelp:"), imp_implementationWithBlock(help), "v@:@")
                note("showHelp: added \(added)")
            }
            if fix("r") {
                let pressed: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in
                    note("priority key command ran")
                }
                let selector = NSSelectorFromString("probeHelp:")
                class_addMethod(UIViewController.self, selector, imp_implementationWithBlock(pressed), "v@:@")
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    let command = UIKeyCommand(input: "?", modifierFlags: .command, action: selector)
                    command.wantsPriorityOverSystemBehavior = true
                    front?.addKeyCommand(command)
                    note(
                        "priority key command on \(front.map { String(describing: Swift.type(of: $0)).prefix(40) } ?? "none")"
                    )
                }
            }
        }

        /// Logs each of UIApplication's and UIWindow's own methods that take a key event, the first that UIKit has of it,
        /// before any key command or press is made of it
        nonisolated private static func watchKeyEvents() {
            for type in [UIApplication.self, UIWindow.self] as [AnyClass] {
                var count: UInt32 = 0
                guard let methods = class_copyMethodList(type, &count) else { continue }
                defer { free(methods) }
                for method in UnsafeBufferPointer(start: methods, count: Int(count)) {
                    let name = NSStringFromSelector(method_getName(method))
                    guard name.contains("Key"), name.contains("vent"), let raw = method_getTypeEncoding(method) else {
                        continue
                    }
                    let encoding = String(cString: raw)
                    // Whether a shortcut took the key
                    if encoding == "B28@0:8@16B24" {
                        typealias Taken = @convention(c) (AnyObject, Selector, UnsafeRawPointer?, Bool) -> Bool
                        let call = unsafeBitCast(method_getImplementation(method), to: Taken.self)
                        let selector = method_getName(method)
                        let block: @convention(block) (AnyObject, UnsafeRawPointer?, Bool) -> Bool = {
                            target, event, flag in
                            let result = call(target, selector, event, flag)
                            say("> \(name) \(result)")
                            return result
                        }
                        method_setImplementation(method, imp_implementationWithBlock(block))
                        continue
                    }
                    // One argument, an object or a pointer, and nothing or a Bool returned
                    let pointer = encoding.hasSuffix("0:8@16") || encoding.hasSuffix("0:8^{__IOHIDEvent=}16")
                    guard pointer, let kind = encoding.first, kind == "v" || kind == "B" else {
                        say("unwatched \(type) \(name) \(encoding)")
                        continue
                    }
                    let original = method_getImplementation(method)
                    let selector = method_getName(method)
                    if kind == "v" {
                        typealias Call = @convention(c) (AnyObject, Selector, UnsafeRawPointer?) -> Void
                        let call = unsafeBitCast(original, to: Call.self)
                        let block: @convention(block) (AnyObject, UnsafeRawPointer?) -> Void = { target, event in
                            say("> \(name)", state: true)
                            call(target, selector, event)
                        }
                        method_setImplementation(method, imp_implementationWithBlock(block))
                    } else {
                        typealias Call = @convention(c) (AnyObject, Selector, UnsafeRawPointer?) -> Bool
                        let call = unsafeBitCast(original, to: Call.self)
                        let block: @convention(block) (AnyObject, UnsafeRawPointer?) -> Bool = { target, event in
                            let result = call(target, selector, event)
                            say("> \(name) \(result)", state: true)
                            return result
                        }
                        method_setImplementation(method, imp_implementationWithBlock(block))
                    }
                    say("watching \(type) \(name)")
                }
            }
        }

        /// From wherever UIKit calls: its event methods may run off the main thread
        nonisolated private static func say(_ entry: String, state wanted: Bool = false) {
            if Thread.isMainThread {
                MainActor.assumeIsolated { note(wanted ? entry + " " + state() : entry) }
            } else {
                DispatchQueue.main.async { note(entry + " (off the main thread)") }
            }
        }

        /// The windows, the one with the keys starred, and the app's state
        private static func state() -> String {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let windows = scenes.flatMap(\.windows).map {
                String(describing: Swift.type(of: $0)).prefix(30) + ($0.isKeyWindow ? "*" : "")
            }
            return "app \(UIApplication.shared.applicationState.rawValue) windows \(windows.joined(separator: ","))"
        }

        private static func swap(_ type: AnyClass, _ old: Selector, _ new: Selector) {
            guard let from = class_getInstanceMethod(type, old), let to = class_getInstanceMethod(type, new) else {
                note("no \(old)")
                return
            }
            // Where the class inherits the method, one of its own, so that no other class gets the probe's
            if class_addMethod(type, old, method_getImplementation(to), method_getTypeEncoding(to)) {
                class_replaceMethod(type, new, method_getImplementation(from), method_getTypeEncoding(from))
            } else {
                method_exchangeImplementations(from, to)
            }
        }

        static func keys(_ command: UIKeyCommand) -> String {
            var flags = ""
            if command.modifierFlags.contains(.control) { flags += "^" }
            if command.modifierFlags.contains(.alternate) { flags += "~" }
            if command.modifierFlags.contains(.shift) { flags += "+" }
            if command.modifierFlags.contains(.command) { flags += "@" }
            let off = command.attributes.contains(.disabled) ? "(off)" : ""
            return flags + (command.input ?? "?").debugDescription + off
        }

        /// The first responder's chain, or that of the front controller's view with none: each with its key commands
        static func chain() -> String {
            let first = UIResponder.probeFirst
            var next: UIResponder? = first ?? front?.view
            var parts: [String] = []
            while let responder = next, parts.count < 40 {
                let commands = responder is UIApplication ? [] : (responder.keyCommands ?? [])
                let own = commands.map(keys).joined(separator: " ")
                if !own.isEmpty || responder === first {
                    parts.append("\(String(describing: type(of: responder)).prefix(50)) [\(own)]")
                }
                next = responder.next
            }
            return "first responder \(first.map { String(describing: type(of: $0)) } ?? "NONE"); chain "
                + parts.joined(separator: " > ")
        }

        static var front: UIViewController? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            var top = scenes.compactMap(\.keyWindow).first?.rootViewController
            while let over = top?.presentedViewController { top = over }
            return top
        }
    }

    extension UIResponder {
        private static weak var probeFound: UIResponder?

        static var probeFirst: UIResponder? {
            probeFound = nil
            UIApplication.shared.sendAction(#selector(probeRecordFirst), to: nil, from: nil, for: nil)
            guard let found = probeFound, !(found is UIWindow), found is UIView || found is UIViewController else {
                return nil
            }
            return found
        }

        @objc fileprivate func probeRecordFirst() {
            UIResponder.probeFound = self
        }
    }

    private final class ProbeTaker: UIView {
        override var canBecomeFirstResponder: Bool { true }
    }

    extension UIApplication {
        @objc fileprivate func probeSendEvent(_ event: UIEvent) {
            if let presses = event as? UIPressesEvent {
                for press in presses.allPresses where press.phase == .began {
                    let key = press.key.map {
                        "\($0.charactersIgnoringModifiers.debugDescription) \($0.modifierFlags.rawValue)"
                    }
                    KeyProbe.note("press \(key ?? "no key"); \(KeyProbe.chain())")
                }
            }
            probeSendEvent(event)
        }

        @objc fileprivate func probeSendAction(
            _ action: Selector, to target: Any?, from sender: Any?, for event: UIEvent?
        ) -> Bool {
            let done = probeSendAction(action, to: target, from: sender, for: event)
            if action != #selector(UIResponder.probeRecordFirst) {
                let from = sender.map { String(describing: type(of: $0)) } ?? "nil"
                KeyProbe.note(
                    "action \(action) from \(from) to \(target.map { String(describing: type(of: $0)) } ?? "nil"): \(done)"
                )
            }
            return done
        }

        @objc fileprivate func probeBuildMenu(with builder: any UIMenuBuilder) {
            probeBuildMenu(with: builder)
            guard builder.system == UIMenuSystem.main else { return }
            if KeyProbe.fix("f") { builder.remove(menu: .find) }
            if KeyProbe.fix("x") { builder.remove(menu: .help) }
            var found: [String] = []
            @MainActor func walk(_ menu: UIMenu) {
                for child in menu.children {
                    if let inner = child as? UIMenu {
                        walk(inner)
                    } else if let command = child as? UIKeyCommand {
                        found.append("\(command.title)=\(KeyProbe.keys(command))")
                        if command.input == "?" || command.input == "/" {
                            KeyProbe.note(
                                "menu item for help: '\(command.title)' \(KeyProbe.keys(command)) \(String(describing: command.action)) in \(menu.identifier.rawValue)"
                            )
                        }
                    } else if let command = child as? UICommand {
                        found.append("\(command.title)\(command.attributes.contains(.disabled) ? "(off)" : "")")
                    } else {
                        found.append("<\(type(of: child)) \(child.title)>")
                    }
                }
            }
            if let root = builder.menu(for: .root) { walk(root) }
            KeyProbe.note("menu built: \(found.count) items")
        }
    }

    extension UIViewController {
        @objc fileprivate func probeViewDidAppear(_ animated: Bool) {
            probeViewDidAppear(animated)
            guard KeyProbe.fix("t"), presentingViewController != nil || parent == nil else { return }
            // A turn later, once a field of the screen has taken any focus
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.view.window != nil, self.presentedViewController == nil else { return }
                if let first = UIResponder.probeFirst as? UIView, first.isDescendant(of: self.view) { return }
                let taker = ProbeTaker()
                self.view.addSubview(taker)
                KeyProbe.note(
                    "taker in \(String(describing: type(of: self)).prefix(60)): \(taker.becomeFirstResponder())")
            }
        }
    }
#endif

extension KeyProbe {
    static var username: UITextContentType? { fix("u") ? nil : UITextContentType.username }
    static var password: UITextContentType? {
        if fix("o") { return UITextContentType.oneTimeCode }
        return fix("p") ? nil : UITextContentType.password
    }
}

#if !DEBUG
    @MainActor
    enum KeyProbe {
        static func fix(_ name: Character) -> Bool { false }
        static func menuBody(game: Bool, about: Bool, blocked: Bool) {}
        static func note(_ entry: String) {}
    }
#endif
