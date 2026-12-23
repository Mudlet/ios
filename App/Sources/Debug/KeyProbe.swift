import GameController
import ObjectiveC
import UIKit

/// A probe, never to be merged: logs each key as UIKit delivers it, and the simulator's keyboard coming and going
enum KeyProbe {
    @MainActor static func start() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
            let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.keyProbeSend(_:)))
        else { return }
        method_exchangeImplementations(old, new)
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                NSLog("%@", "KEYPROBE \(name.rawValue)")
            }
        }
        NSLog("%@", "KEYPROBE start, a keyboard: \(GCKeyboard.coalesced != nil)")
    }
}

extension UIApplication {
    @objc func keyProbeSend(_ event: UIEvent) {
        if let presses = event as? UIPressesEvent {
            for press in presses.allPresses {
                let key = press.key.map { "\($0.keyCode.rawValue) flags \($0.modifierFlags.rawValue)" } ?? "none"
                NSLog("%@", "KEYPROBE phase \(press.phase.rawValue) key \(key)")
            }
        }
        keyProbeSend(event)
    }
}
