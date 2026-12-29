#if DEBUG
    import SwiftUI
    import UIKit

    enum StopProbe {
        static func log(_ text: String) {
            let line = String(format: "%.3f ", Date().timeIntervalSince1970) + text + "\n"
            guard let file = fopen("/tmp/stop-probe.log", "a") else { return }
            fputs(line, file)
            fclose(file)
        }

        @MainActor static func start() {
            guard let old = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
                let new = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.probedSendEvent(_:)))
            else { return }
            method_exchangeImplementations(old, new)
            log("start")
        }
    }

    /// A form with a switch, and nothing of the app's
    struct BareToggle: View {
        @State private var on = false

        var body: some View {
            let _ = StopProbe.log("body \(on)")
            NavigationStack {
                Form {
                    Toggle(isOn: Binding(get: { on }, set: { StopProbe.log("set \($0)"); on = $0 })) {
                        Text(verbatim: "Bare switch")
                    }
                }
                .navigationTitle(Text(verbatim: "Bare"))
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    extension UIWindow {
        @objc func probedSendEvent(_ event: UIEvent) {
            let touches = event.type == .touches ? event.allTouches ?? [] : []
            for touch in touches {
                StopProbe.log("send phase \(touch.phase.rawValue) in \(touch.view.map { "\(type(of: $0))" } ?? "none") at \(touch.location(in: self))")
            }
            probedSendEvent(event)
            for touch in touches {
                let states = (touch.gestureRecognizers ?? []).map { "\(type(of: $0)):\($0.state.rawValue)" }
                StopProbe.log("sent phase \(touch.phase.rawValue) in \(touch.view.map { "\(type(of: $0))" } ?? "none") recognizers \(states)")
            }
        }
    }
#endif
