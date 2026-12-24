import SwiftUI
import UIKit

/// For the test to read, on the Mac's own disk, which a simulator's app can write
func cancelTrace(_ what: String) {
    let line = "\(Date().timeIntervalSince1970) \(what)\n"
    let file = URL(fileURLWithPath: "/tmp/cancel-trace.log")
    if let handle = try? FileHandle(forWritingTo: file) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: file)
    }
}

@MainActor
enum CancelProbe {
    static let fix = UserDefaults.standard.string(forKey: "cancelFix") ?? "none"

    static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    static func start() {
        for (type, old, new) in [
            (UIWindow.self as AnyClass, #selector(UIWindow.sendEvent(_:)), #selector(UIWindow.cancelSendEvent(_:))),
            (
                UIApplication.self as AnyClass, #selector(UIApplication.sendAction(_:to:from:for:)),
                #selector(UIApplication.cancelSendAction(_:to:from:for:))
            ),
        ] {
            if let a = class_getInstanceMethod(type, old), let b = class_getInstanceMethod(type, new) {
                method_exchangeImplementations(a, b)
            }
        }
    }

    /// Every such recognizer, with who it tells, and every search controller
    static func look(_ when: String) {
        for window in windows {
            walk(window) { view in
                for one in view.gestureRecognizers ?? [] where "\(type(of: one))".contains("Passthrough") {
                    cancelTrace("\(when) recognizer on \(type(of: view)) delegate \(one.delegate.map { "\(type(of: $0))" } ?? "-") \(one)")
                }
                for one in view.interactions where "\(type(of: one))".contains("Passthrough") {
                    cancelTrace("\(when) interaction on \(type(of: view)) \(one)")
                }
            }
        }
        for search in searches { cancelTrace("\(when) search active \(search.isActive) \(type(of: search))") }
    }

    static var searches: [UISearchController] {
        var found: [UISearchController] = []
        func visit(_ controller: UIViewController) {
            if let one = controller.navigationItem.searchController, !found.contains(one) { found.append(one) }
            controller.children.forEach(visit)
            if let presented = controller.presentedViewController, presented.presentingViewController === controller {
                visit(presented)
            }
        }
        windows.compactMap(\.rootViewController).forEach(visit)
        return found
    }

    private static func walk(_ view: UIView, _ see: (UIView) -> Void) {
        see(view)
        view.subviews.forEach { walk($0, see) }
    }
}

extension UIWindow {
    @objc fileprivate func cancelSendEvent(_ event: UIEvent) {
        let touches = event.type == .touches ? Array(event.allTouches ?? []) : []
        for touch in touches where touch.phase != .stationary {
            cancelTrace("touch \(touch.phase.rawValue) on \(touch.view.map { "\(type(of: $0))".prefix(40) } ?? "none")")
        }
        cancelSendEvent(event)
        for touch in touches where touch.phase != .stationary {
            let states = (touch.gestureRecognizers ?? []).filter { $0.state != .possible }
            for one in states { cancelTrace("  \(one)") }
        }
    }
}

extension UIApplication {
    @objc fileprivate func cancelSendAction(
        _ action: Selector, to target: Any?, from sender: Any?, for event: UIEvent?
    ) -> Bool {
        cancelTrace("action \(action) to \(target.map { "\(type(of: $0))" } ?? "none")")
        return cancelSendAction(action, to: target, from: sender, for: event)
    }
}
