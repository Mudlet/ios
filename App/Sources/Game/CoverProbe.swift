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

    /// The list's cell with the keyboard's focus, in the probe's window
    var focusedCell: UICollectionViewCell? {
        view?.window?.windowScene?.focusSystem?.focusedItem as? UICollectionViewCell
    }

    /// Takes the keyboard from a search bar in the probe's window, and from nothing else there, as the input line of a
    /// game beside the probe's screen
    func endSearching() {
        guard let window = view?.window, let bar = Self.searchBar(in: window) else { return }
        bar.resignFirstResponder()
    }

    /// The one being typed in, which is a first responder as its field is
    private static func searchBar(in view: UIView) -> UISearchBar? {
        if let bar = view as? UISearchBar { return bar.isFirstResponder ? bar : nil }
        for part in view.subviews {
            if let bar = searchBar(in: part) { return bar }
        }
        return nil
    }

    /// Looked for in the views, as an action with no target finds only the first responder of the window with the keys,
    /// not that of an iPad's other one
    private static func typing(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view is UITextInput ? view : nil }
        for part in view.subviews {
            if let field = typing(in: part) { return field }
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
