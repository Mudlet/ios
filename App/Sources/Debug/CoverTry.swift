import SwiftUI
import UIKit

/// Probe, not to merge: ways to give what comes up over a game a hardware keyboard, and who has it, told as the
/// window's identifier
enum CoverTry {
    static var number: Int { UserDefaults.standard.integer(forKey: "coverTry") }

    @MainActor static func watch() {
        Task { @MainActor in
            while !Task.isCancelled {
                Found.last = nil
                UIApplication.shared.sendAction(#selector(UIResponder.isFound(_:)), to: nil, from: nil, for: nil)
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    let item = scene.focusSystem?.focusedItem
                    let first = Found.last.map { chain($0) } ?? "none"
                    var focus = "none"
                    if let item { focus = home(item) + "/" + String(String(describing: type(of: item)).prefix(60)) }
                    for window in scene.windows {
                        window.accessibilityIdentifier =
                            "keys: first \(first) ; focus \(focus) ; key \(window.isKeyWindow)"
                    }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    @MainActor static func chain(_ responder: UIResponder) -> String {
        var names: [String] = []
        var next: UIResponder? = responder
        while let now = next, names.count < 4 {
            if names.isEmpty || now is UIViewController || now is UIWindow {
                names.append(String(String(describing: type(of: now)).prefix(45)))
            }
            next = now.next
        }
        return names.joined(separator: "<")
    }

    @MainActor static func home(_ item: UIFocusItem) -> String {
        var next: (any UIFocusEnvironment)? = item
        while let now = next {
            if let screen = now as? UIViewController {
                return screen.presentingViewController != nil ? "over" : "under"
            }
            next = now.parentFocusEnvironment
        }
        return "?"
    }

    @MainActor enum Found { static weak var last: UIResponder? }
}

extension UIResponder {
    @objc fileprivate func isFound(_ sender: Any?) { CoverTry.Found.last = self }
}

private final class KeyView: UIView {
    override var canBecomeFirstResponder: Bool { true }
}

private struct KeyViewView: UIViewRepresentable {
    let box: Box
    final class Box { weak var view: UIView? }
    func makeUIView(context: Context) -> UIView {
        let view = KeyView()
        box.view = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { box.view = view }
}

struct CoverTries: ViewModifier {
    @State private var box = KeyViewView.Box()
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .focused($focused)
            .background(KeyViewView(box: box).accessibilityHidden(true))
            .task {
                try? await Task.sleep(for: .milliseconds(600))
                guard let view = box.view, let window = view.window else { return }
                switch CoverTry.number {
                case 2: view.becomeFirstResponder()
                case 3:
                    var top = window.rootViewController
                    while let next = top?.presentedViewController { top = next }
                    if let top { UIFocusSystem.focusSystem(for: view)?.requestFocusUpdate(to: top) }
                case 4: focused = true
                default: break
                }
            }
    }
}
