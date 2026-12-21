import SwiftUI
import UIKit

extension View {
    /// Takes the keyboard's keys for this screen as it shows, unless something in it already has them: on an iPhone a
    /// key reaches no `keyboardShortcut` of a screen while nothing in it is the first responder, as when it is
    /// presented over a screen that kept them, so Escape would not reach its Done. An iPad gives a screen the keys
    func takesKeys() -> some View {
        background(KeyTaker().accessibilityHidden(true))
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// The first responder, if any: UIKit tells it only to an action sent to no one, which goes to it first. With none,
    /// the action goes to the key window or the application, which are no one's focus
    static var first: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(recordFirst), to: nil, from: nil, for: nil)
        guard let found, !(found is UIWindow), found is UIView || found is UIViewController else { return nil }
        return found
    }

    @objc private func recordFirst() {
        UIResponder.found = self
    }
}

private struct KeyTaker: UIViewRepresentable {
    func makeUIView(context: Context) -> KeyTakerView {
        let view = KeyTakerView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: KeyTakerView, context: Context) {}
}

private final class KeyTakerView: UIView {
    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        // A turn later, once the presentation has put this screen in place and its own fields have taken any focus
        Task { @MainActor [weak self] in self?.takeUnlessHeld() }
    }

    private func takeUnlessHeld() {
        guard let screen = screenView, window != nil else { return }
        if let first = UIResponder.first as? UIView, first.isDescendant(of: screen) { return }
        becomeFirstResponder()
    }

    /// The view of the controller this screen was presented in, or the window's root's
    private var screenView: UIView? {
        var responder: UIResponder? = self
        var controller: UIViewController?
        while let next = responder {
            if let found = next as? UIViewController {
                controller = found
                if found.presentingViewController != nil && found.parent == nil { break }
            }
            responder = next.next
        }
        return controller?.view
    }
}
