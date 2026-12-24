import UIKit

/// For the test to read, on the Mac's own disk, which a simulator's app can write
func digitTrace(_ what: String) {
    let line = "\(Date().timeIntervalSince1970) \(what)\n"
    let file = URL(fileURLWithPath: "/tmp/digit-trace.log")
    if let handle = try? FileHandle(forWritingTo: file) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: file)
    }
}

@MainActor
enum DigitProbe {
    static func start() {
        for (old, new) in [
            (#selector(UIApplication.sendEvent(_:)), #selector(UIApplication.digitSendEvent(_:))),
            (
                #selector(UIApplication.sendAction(_:to:from:for:)),
                #selector(UIApplication.digitSendAction(_:to:from:for:))
            ),
        ] {
            if let a = class_getInstanceMethod(UIApplication.self, old),
                let b = class_getInstanceMethod(UIApplication.self, new)
            {
                method_exchangeImplementations(a, b)
            }
        }
    }

    static var focus: String {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if let item = scene.focusSystem?.focusedItem { return String(String(describing: type(of: item)).prefix(30)) }
        }
        return "-"
    }

    static var responder: String {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if let one = first(in: window) { return String(String(describing: type(of: one)).prefix(30)) }
            }
        }
        return "-"
    }

    private static func first(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for one in view.subviews { if let found = first(in: one) { return found } }
        return nil
    }
}

extension UIApplication {
    @objc fileprivate func digitSendEvent(_ event: UIEvent) {
        if let presses = (event as? UIPressesEvent)?.allPresses {
            for press in presses {
                digitTrace(
                    "press\(press.phase.rawValue):\(press.key?.keyCode.rawValue ?? -1)+\(event.modifierFlags.rawValue >> 16)/\(DigitProbe.focus)/\(DigitProbe.responder)"
                )
            }
        }
        digitSendEvent(event)
    }

    @objc fileprivate func digitSendAction(_ action: Selector, to target: Any?, from sender: Any?, for event: UIEvent?)
        -> Bool
    {
        digitTrace("action:\(action)")
        return digitSendAction(action, to: target, from: sender, for: event)
    }
}
