import SwiftUI
import UIKit

/// Takes the keys from the field typed in, for a SwiftUI view's focus to be asked for after it. On an iPad whose
/// keyboard was attached before the field was tapped, iPadOS keeps the focus in the field whatever SwiftUI asks, and
/// once the field alone has resigned, nothing has the focus and SwiftUI's requests are dropped until the next key. From
/// a UIKit view that is the first responder and can be focused, the focus goes on to where SwiftUI asks.
@MainActor
final class KeysTaker {
    fileprivate weak var view: TakerView?
    /// Whether the keys may be taken: false once what asked for them has ended, though it may ask once more. The view
    /// can be focused no longer then, or the arrows and Tab of Full Keyboard Access would stop at it
    var takes = false {
        didSet {
            view?.takes = takes
            view?.focusable = false
        }
    }

    /// The focus has come where it was asked for: the keys go on through the view, but the arrows and Tab of Full
    /// Keyboard Access do not stop at it
    func handedOver() { view?.focusable = false }

    /// Only where there is a focus to move, on an iPad: an iPhone's field gives the keys up by itself. Not from what is
    /// over the screen, nor from another window.
    func take(unless cover: CoverProbe) {
        view?.focusable = takes
        guard takes, let view, !view.isFirstResponder, !cover.covered, view.window?.isKeyWindow == true,
            UIFocusSystem.focusSystem(for: view) != nil
        else { return }
        view.becomeFirstResponder()
    }

    fileprivate final class TakerView: UIView {
        var takes = false
        override var canBecomeFirstResponder: Bool { takes }
        var focusable = false
        override var canBecomeFocused: Bool { focusable }
        // A view that takes no touches cannot be focused either
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    }
}

extension View {
    /// Puts the taker in this view's background, as it takes the keys only from within a window
    func keysTaker(_ taker: KeysTaker) -> some View {
        background(KeysTakerView(taker: taker).accessibilityHidden(true))
    }
}

private struct KeysTakerView: UIViewRepresentable {
    let taker: KeysTaker

    func makeUIView(context: Context) -> KeysTaker.TakerView {
        let view = KeysTaker.TakerView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: KeysTaker.TakerView, context: Context) {
        taker.view = view
        view.takes = taker.takes
    }
}
