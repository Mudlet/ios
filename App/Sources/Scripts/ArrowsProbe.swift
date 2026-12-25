import SwiftUI

/// Probe: what the list around a row says of selection and focus, and with -arrowsOnlyMove what it does with it off
struct ArrowsProbe: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            var next = superview
            while let view = next, !(view is UICollectionView) { next = view.superview }
            guard let list = next as? UICollectionView else {
                window.accessibilityIdentifier = "no list"
                return
            }
            let asks = #selector(
                UICollectionViewDelegate.collectionView(_:selectionFollowsFocusForItemAt:))
            let was = list.selectionFollowsFocus
            if ProcessInfo.processInfo.arguments.contains("-arrowsOnlyMove") { list.selectionFollowsFocus = false }
            window.accessibilityIdentifier =
                "follows \(was) now \(list.selectionFollowsFocus) delegate \(list.delegate?.responds(to: asks) == true)"
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}
}
