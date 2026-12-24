import SwiftUI
import UIKit

/// A probe, never to be merged: where the keyboard's focus is and goes on the start screen
@MainActor
enum FocusProbe {
    static var mode: String { UserDefaults.standard.string(forKey: "returnProbe") ?? "none" }

    static func say(_ text: String) { NSLog("%@", "TAPPROBE focus " + text) }

    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    static var system: UIFocusSystem? {
        guard let window else { return nil }
        let found = UIFocusSystem.perform(NSSelectorFromString("focusSystemForEnvironment:"), with: window)
        return found?.takeUnretainedValue() as? UIFocusSystem
    }

    static func name(_ thing: Any?) -> String {
        guard let thing else { return "nil" }
        let label = (thing as? UIView)?.accessibilityLabel ?? ""
        return "\(String(describing: type(of: thing)).prefix(60))<\(label.prefix(30))>"
    }

    static func responder(in view: UIView?) -> UIView? {
        guard let view else { return nil }
        if view.isFirstResponder { return view }
        for sub in view.subviews { if let found = responder(in: sub) { return found } }
        return nil
    }

    static var state: String {
        let system = system
        return "kit=\(system == nil ? "no system" : name(system?.focusedItem)) first=\(name(responder(in: window)))"
    }

    static func lists(in view: UIView?) -> [UICollectionView] {
        guard let view else { return [] }
        return (view as? UICollectionView).map { [$0] } ?? view.subviews.flatMap { lists(in: $0) }
    }

    static func focusable(in view: UIView, _ depth: Int = 0) {
        if view.canBecomeFocused { say("  can: \(depth) \(name(view))") }
        for sub in view.subviews { focusable(in: sub, depth + 1) }
    }

    /// Asks UIKit for the first row in view
    static func ask() {
        guard let window, let system else { return say("kit: no system") }
        for list in lists(in: window) {
            guard let at = list.indexPathsForVisibleItems.min(), let cell = list.cellForItem(at: at) else { continue }
            say("kit: \(name(list)) \(at) cell can=\(cell.canBecomeFocused) allows=\(list.allowsFocus)")
            focusable(in: cell)
            system.requestFocusUpdate(to: cell)
            system.updateFocusIfNeeded()
            say("kit: asked, \(state)")
            return
        }
        say("kit: no list")
    }

    static func attach() {
        typealias Attach = @convention(c) (Bool, UInt32) -> Void
        guard
            let kit = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW),
            let found = dlsym(kit, "GSEventSetHardwareKeyboardAttached")
        else { return say("cannot attach") }
        unsafeBitCast(found, to: Attach.self)(true, 0)
    }

    static func start() {
        if mode.hasPrefix("keep") {
            Task {
                while !Task.isCancelled {
                    attach()
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
        Task {
            while !Task.isCancelled {
                say("tick keyboard=\(PadConditions.shared.hardwareKeyboard) \(state)")
                try? await Task.sleep(for: .seconds(2))
            }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { say("moved, \(state)") }
        }
        center.addObserver(forName: UIFocusSystem.movementDidFailNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { say("a move failed, \(state)") }
        }
        center.addObserver(forName: UITextField.textDidBeginEditingNotification, object: nil, queue: .main) { note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let field = object as? UISearchTextField else { return }
                say("search begins, automatic return \(field.enablesReturnKeyAutomatically)")
                if !["none", "now", "keep"].contains(mode) {
                    field.enablesReturnKeyAutomatically = false
                    field.reloadInputViews()
                }
            }
        }
        center.addObserver(forName: UITextField.textDidEndEditingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { say("editing ends") }
        }
    }
}
