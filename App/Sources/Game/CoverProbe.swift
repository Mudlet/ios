import SwiftUI
import UIKit

/// Whether anything is presented over the screen it is put in (`coverProbe`), read as a key's action runs: a sheet,
/// alert or cover of the screen's own, or of a view it cannot see, as the input's history or a launch notice. SwiftUI
/// drops a presentation asked for under one and leaves its flag set, so nothing could be shown by it again; and the
/// menu's keys would act on the game behind it. UIKit tells no one of a presentation, so this asks it at the time.
@MainActor
final class CoverProbe {
    fileprivate weak var view: UIView?

    /// False while the probe is in no window yet, as nothing is presented over a screen not shown
    var covered: Bool {
        guard let view, let window = view.window, var top = window.rootViewController else { return false }
        // The windows over the scene's (`OverlayWindow`: the transfers' and a script's file pick's) present their
        // questions and sheets there; a keyboard's windows present nothing. A map file's holds the scene by itself
        let above = window.windowScene?.windows.contains {
            $0 !== window && !$0.isHidden && $0.windowLevel > window.windowLevel
                && ($0 is HoldingWindow || $0.rootViewController?.presentedViewController != nil)
        }
        if above == true { return true }
        while let presented = top.presentedViewController { top = presented }
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard var own = responder as? UIViewController else { return false }
        while let parent = own.parent { own = parent }
        return top !== own
    }

    /// The field or the editor being typed in in the probe's window, on its screen or over it
    var typing: UIResponder? {
        let focused = FirstResponder()
        // With no target an action goes to the first responder
        UIApplication.shared.sendAction(#selector(UIResponder.nameItself), to: nil, from: focused, for: nil)
        guard let field = focused.responder as? UIView & UITextInput, field.window === view?.window else { return nil }
        return field
    }
}

private final class FirstResponder {
    var responder: UIResponder?
}

extension UIResponder {
    @objc fileprivate func nameItself(_ sender: Any) {
        (sender as? FirstResponder)?.responder = self
    }
}

extension View {
    /// Puts the probe in this view's background, for it to find the controller that presents over it
    func coverProbe(_ probe: CoverProbe) -> some View {
        background(CoverProbeView(probe: probe).accessibilityHidden(true))
    }
}

private struct CoverProbeView: UIViewRepresentable {
    let probe: CoverProbe

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        probe.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        probe.view = view
    }
}
