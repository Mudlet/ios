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
        private weak var list: UICollectionView?
        /// A row of the list has had the focus, which comes back to it once the page it opened has closed: iPadOS
        /// leaves it nowhere then. Without a keyboard none has had it
        private var hadFocus = false
        /// The list has gone from the window, and not only this row out of its sight
        private var listLeft = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil else {
                listLeft = list?.window == nil
                return
            }
            var next = superview
            while let view = next, !(view is UICollectionView) { next = view.superview }
            guard let list = next as? UICollectionView else { return }
            self.list = list
            list.selectionFollowsFocus = false
            list.remembersLastFocusedIndexPath = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification, object: nil)
            guard hadFocus, listLeft else { return }
            hadFocus = false
            // Once the list is laid out again
            DispatchQueue.main.async { UIFocusSystem.focusSystem(for: list)?.requestFocusUpdate(to: list) }
        }

        @objc private func focusMoved(_ note: Notification) {
            guard let list,
                let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext,
                let row = context.nextFocusedItem as? UIView
            else { return }
            if row.isDescendant(of: list) { hadFocus = true }
        }
    }

    func makeUIView(context: Context) -> Finder {
        let finder = Finder()
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}
}
