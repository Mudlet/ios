import UIKit
import UserNotifications

/// A probe, never to be merged: cancels a touch on a key over the keyboard 0.3 s after it began, in the way the launch
/// argument -cancelTouch names, for what the simulator's log says of each
@MainActor
enum TouchCanceller {
    private static var window: UIWindow?

    static func cancel(_ touch: UITouch) {
        guard let way = UserDefaults.standard.string(forKey: "cancelTouch"), let view = touch.view,
            !(view is UITextView)
        else { return }
        TapProbe.say("way \(way): the touch began")
        if way == "recognizer" {
            let recognizer = Claims(target: nil, action: nil)
            touch.window?.addGestureRecognizer(recognizer)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.3))
                TapProbe.say("way \(way): now")
                recognizer.state = .began
            }
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            TapProbe.say("way \(way): now")
            switch way {
            case "removed": view.removeFromSuperview()
            case "all": UIApplication.shared.perform(NSSelectorFromString("_cancelAllTouches"))
            case "window":
                guard let scene = view.window?.windowScene else { return }
                let over = UIWindow(windowScene: scene)
                over.windowLevel = .alert
                over.rootViewController = UIViewController()
                over.makeKeyAndVisible()
                window = over
            case "ask": UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
            case "leave":
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            case "keyboard": view.window?.endEditing(true)
            default: break
            }
        }
    }

    private final class Claims: UIGestureRecognizer {
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {}
    }
}
