import SwiftUI
import UIKit

/// Takes the keys from the field typed in, for a SwiftUI view's focus to be asked for after it. On an iPad whose
/// keyboard was attached before the field was tapped, iPadOS keeps the focus in the field whatever SwiftUI asks, and
/// once the field alone has resigned, nothing has the focus and SwiftUI's requests are dropped until the next key. A
/// UIKit view that can be focused, within the SwiftUI view that asks, takes the keys as the first responder: SwiftUI then
/// gives its view the focus, and the keys go up to it. From beside that view, as behind it, the request is dropped too.
@MainActor
final class KeysTaker {
    fileprivate weak var view: TakerView?
    /// Whether the keys may be taken: false once what asked for them has ended, though it may ask once more. The view
    /// can be focused no longer then, or the arrows and Tab of Full Keyboard Access would stop at it
    var takes = false {
        didSet { view?.takes = takes }
    }
    /// Told as what comes over the text takes the keys from it (`giveKeysUp`)
    var onGivenUp: () -> Void = {}

    /// Whether there is a focus to move, as on an iPad: an iPhone's field gives the keys up by itself
    var isNeeded: Bool { view.flatMap { UIFocusSystem.focusSystem(for: $0) } != nil }

    /// Not from what is over the screen, nor from another window
    func take(unless cover: CoverProbe) {
        guard takes, isNeeded, let view, !view.isFirstResponder, !cover.covered, view.window?.isKeyWindow == true
        else { return }
        view.becomeFirstResponder()
    }

    /// Once what asked for them has ended and nothing else has taken them: it would seem to have them still
    func leave() {
        if !takes, view?.isFirstResponder == true { view?.resignFirstResponder() }
    }

    final class TakerView: UIView {
        fileprivate(set) var takes = false
        fileprivate weak var taker: KeysTaker?
        override var canBecomeFirstResponder: Bool { takes }
        override var canBecomeFocused: Bool { takes }
        // A view that takes no touches cannot be focused either
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    }
}

extension UIView {
    /// What has the keys gives them up to what comes over it, as a popover, say, leaves them where they are
    func giveKeysUp() {
        resignFirstResponder()
        (self as? KeysTaker.TakerView)?.taker?.onGivenUp()
    }
}

extension View {
    /// Puts the taker in this view's background: before `focusable`, as it is to be within what has the focus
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
        view.taker = taker
        view.takes = taker.takes
    }
}
