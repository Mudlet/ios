import SwiftUI

extension View {
    /// For a list's row that is a link to a page: a hardware keyboard's arrows only go to it, and Return opens it. iPadOS
    /// has a list of links select the row the focus comes to, which opens each on the way, as the pages beside a sidebar
    /// change (the settings' are left so). One such row is enough for its list.
    func opensOnReturn() -> some View {
        background(OpensOnReturn().accessibilityHidden(true))
    }
}

/// Finds the row's list, for what SwiftUI has no way to ask of it
private struct OpensOnReturn: UIViewRepresentable {
    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next = superview
            while let view = next, !(view is UICollectionView) { next = view.superview }
            guard let list = next as? UICollectionView else { return }
            list.selectionFollowsFocus = false
            // Else the focus is on no row once the page has closed
            list.remembersLastFocusedIndexPath = true
        }
    }

    func makeUIView(context: Context) -> Finder {
        let finder = Finder()
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}
}
