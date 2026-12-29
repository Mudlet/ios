import SwiftUI
import UIKit

/// The arrows of a hardware keyboard in a list that begins with rows of text alone: they go to a row with a button only
/// once one is in view, and scroll the list only while something in it has the keys, so one further down would never be
/// reached. `take` gives them to a view of the list's own, from which they scroll it, and then come to the button.
@MainActor
final class ListKeys {
    fileprivate weak var list: UIScrollView?
    // Lazy, as SwiftUI makes a view's state again and again and keeps the first
    private lazy var taker = Taker()

    private final class Taker: UIView {
        override var canBecomeFirstResponder: Bool { true }
    }

    /// Not where anything of the list's screen, or a field, has them already, nor from another of an iPad's windows
    func take(unless cover: CoverProbe) {
        guard !cover.keysHere, cover.typingInWindow == nil, let list, list.window?.isKeyWindow == true else { return }
        // In the list itself, which stays as its rows scroll away
        if taker.superview !== list { list.addSubview(taker) }
        taker.becomeFirstResponder()
    }
}

extension View {
    /// Put on one of the list's first rows, for `keys` to find the list by
    func listKeys(_ keys: ListKeys) -> some View {
        background(ListKeysRow(keys: keys).accessibilityHidden(true))
    }
}

private struct ListKeysRow: UIViewRepresentable {
    let keys: ListKeys

    final class Row: UIView {
        var keys: ListKeys?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var above = superview
            while let view = above, !(view is UIScrollView) { above = view.superview }
            if let list = above as? UIScrollView { keys?.list = list }
        }
    }

    func makeUIView(context: Context) -> Row {
        let view = Row()
        view.isUserInteractionEnabled = false
        view.keys = keys
        return view
    }

    func updateUIView(_ view: Row, context: Context) {}
}
