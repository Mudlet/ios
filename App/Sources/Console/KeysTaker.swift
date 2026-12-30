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
    var takes = false
    /// Whether the SwiftUI view that asked has the focus. On an iPhone that is all there is to say it has the keys, as the
    /// taker is not the first responder there
    var hasFocus = false
    /// Told as what comes over the text takes the keys from it (`giveKeysUp`)
    var onGivenUp: () -> Void = {}

    /// Only where there is a focus to move, on an iPad: an iPhone's field gives the keys up by itself. Not from what is
    /// over the screen, nor from another window.
    func take(unless cover: CoverProbe) {
        guard takes, let view, !view.isFirstResponder, !cover.covered, view.window?.isKeyWindow == true,
            UIFocusSystem.focusSystem(for: view) != nil
        else { return }
        view.becomeFirstResponder()
    }

    /// Once what asked for them has ended and nothing else has taken them: it would seem to have them still
    func leave() {
        if !takes, view?.isFirstResponder == true { view?.resignFirstResponder() }
    }

    final class TakerView: UIView {
        fileprivate weak var taker: KeysTaker?
        var takes: Bool { taker?.takes == true }
        /// The first responder or not
        var hasKeys: Bool {
            isFirstResponder || UserDefaults.standard.integer(forKey: "caretProbe") != 5 && takes && taker?.hasFocus == true
        }
        override var canBecomeFirstResponder: Bool { takes }
        override var canBecomeFocused: Bool { takes }
        // Rather than `isUserInteractionEnabled = false`, with which it could not be focused
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    }
}

extension UIView {
    /// What has the keys gives them up to what comes over it, as a popover, say, leaves them where they are
    func giveKeysUp() {
        let way = UserDefaults.standard.integer(forKey: "caretProbe")
        if way == 3, self is KeysTaker.TakerView { becomeFirstResponder() }
        resignFirstResponder()
        if way == 1 { window?.endEditing(true) }
        if way == 2 { CaretProbe.first()?.resignFirstResponder() }
        (self as? KeysTaker.TakerView)?.taker?.onGivenUp()
        if way == 4 {
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                CaretProbe.first()?.resignFirstResponder()
            }
        }
        CaretProbe.given += 1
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
    }
}
