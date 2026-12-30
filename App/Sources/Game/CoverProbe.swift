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
        // An active search is presented too, and covers nothing
        var next = top
        while let presented = next.presentedViewController {
            next = presented
            if !(presented is UISearchController) { top = presented }
        }
        guard let screen else { return false }
        return top !== screen
    }

    /// The field or the editor being typed in on the probe's screen, not one in what is presented over it
    var typing: UIView? { (screen?.view).flatMap { Self.typing(in: $0) } }

    /// The same, or one over the screen: any in the probe's window
    var typingInWindow: UIView? { (view?.window).flatMap { Self.typing(in: $0) } }

    /// What has a hardware keyboard's keys on the probe's screen: that field, or the view that has them for the console's
    /// caret
    var keys: UIView? { (screen?.view).flatMap { Self.keys(in: $0) } }

    /// The same in the probe's window
    var keysInWindow: UIView? { (view?.window).flatMap { Self.keys(in: $0) } }

    /// The list's cell with the keyboard's focus, in the probe's window
    var focusedCell: UICollectionViewCell? {
        view?.window?.windowScene?.focusSystem?.focusedItem as? UICollectionViewCell
    }

    var inWindow: Bool { view?.window != nil }

    /// Whether the probe's screen is still there, in a window or under what covers the whole one
    var exists: Bool { view != nil }

    /// Whether anything is over the probe's screen, or covers the whole one, under which it is in no window
    var under: Bool { covered || exists && !inWindow }

    /// Whether the probe's screen is being pushed over, or comes back
    var moving: Bool {
        var responder: UIResponder? = view
        while let next = responder {
            if let screen = next as? UIViewController, screen.transitionCoordinator != nil { return true }
            responder = next.next
        }
        return false
    }

    /// Whether anything in the probe's window has the keyboard: a field typed in, or a row or button the arrows came to
    var hasFocus: Bool { typingInWindow != nil || view?.window?.windowScene?.focusSystem?.focusedItem != nil }

    /// Whether anything of the probe's own screen has the keys, typed in or not: a list's row, text selected, or a button
    /// the arrows came to, which the focus system alone tells of
    var keysHere: Bool {
        if let view = screen?.view, Self.firstResponder(in: view) != nil { return true }
        var place: (any UIFocusEnvironment)? = view?.window?.windowScene?.focusSystem?.focusedItem
        while let now = place {
            if let screen, now === screen { return true }
            place = now.parentFocusEnvironment
        }
        return false
    }

    private static func typing(in view: UIView) -> UIView? {
        firstResponder(in: view).flatMap { $0 is UITextInput ? $0 : nil }
    }

    private static func keys(in view: UIView) -> UIView? {
        typing(in: view) ?? first(in: view) { ($0 as? KeysTaker.TakerView)?.hasKeys == true }
    }

    private static func firstResponder(in view: UIView) -> UIView? { first(in: view) { $0.isFirstResponder } }

    /// Looked for in the views, as an action with no target finds only the first responder of the window with the keys,
    /// not that of an iPad's other one
    private static func first(in view: UIView, where fits: (UIView) -> Bool) -> UIView? {
        if fits(view) { return view }
        for part in view.subviews {
            if let first = first(in: part, where: fits) { return first }
        }
        return nil
    }

    /// The outermost controller the probe is in, which is what presents and is presented
    private var screen: UIViewController? {
        var responder: UIResponder? = view
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard var own = responder as? UIViewController else { return nil }
        while let parent = own.parent { own = parent }
        return own
    }
}

extension View {
    /// Puts the probe in this view's background, for it to find the controller that presents over it. `onLeave` runs
    /// each time the view has left its window, as it goes or a page opens over it: `onDisappear` never runs for a page
    /// that closes at once.
    func coverProbe(_ probe: CoverProbe, onLeave: (() -> Void)? = nil) -> some View {
        background(CoverProbeView(probe: probe, onLeave: onLeave).accessibilityHidden(true))
    }

    /// Put on what a presentation shows: `tell` is called with true as it comes up and with false as it has gone
    func tellsWhetherUp(_ tell: @escaping (Bool) -> Void) -> some View {
        onAppear { tell(true) }.onDisappear { tell(false) }
    }
}

private struct CoverProbeView: UIViewRepresentable {
    let probe: CoverProbe
    let onLeave: (() -> Void)?

    final class ProbeView: UIView {
        var onLeave: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window == nil, let onLeave else { return }
            // Not within the update that may have taken the view away, in which a view's state cannot be set
            Task { onLeave() }
        }
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onLeave = onLeave
        probe.view = view
    }
}
