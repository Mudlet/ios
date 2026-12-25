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
        private weak var keeper: ListFocusKeeper?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else {
                keeper?.rowLeft()
                return
            }
            var next = superview
            while let view = next, !(view is UICollectionView) { next = view.superview }
            guard let list = next as? UICollectionView else { return }
            keeper = ListFocusKeeper.of(list)
            keeper?.rowCame()
        }
    }

    func makeUIView(context: Context) -> Finder {
        let finder = Finder()
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}
}

/// A list's own, for as long as it lives: has the arrows only move, and gives the focus back to the row it was on once
/// the page that opened has closed, where iPadOS leaves it on none
@MainActor
private final class ListFocusKeeper: NSObject {
    private static var key: UInt8 = 0

    private weak var list: UICollectionView?
    /// The last row that had the focus. Without a keyboard none has had it, and none gets it
    private var row: IndexPath?
    /// The list has gone from the window, under a page, and not only a row out of its sight
    private var covered = false
    private var givingBack: Task<Void, Never>?

    static func of(_ list: UICollectionView) -> ListFocusKeeper {
        if let kept = objc_getAssociatedObject(list, &key) as? ListFocusKeeper { return kept }
        let keeper = ListFocusKeeper(list)
        objc_setAssociatedObject(list, &key, keeper, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return keeper
    }

    private init(_ list: UICollectionView) {
        self.list = list
        super.init()
        list.selectionFollowsFocus = false
        NotificationCenter.default.addObserver(
            self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification, object: nil)
    }

    @objc private func focusMoved(_ note: Notification) {
        guard let list,
            let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
        else { return }
        var next = context.nextFocusedItem as? UIView
        while let view = next, !(view is UICollectionViewCell) { next = view.superview }
        if let cell = next as? UICollectionViewCell, let at = list.indexPath(for: cell) { row = at }
    }

    func rowLeft() {
        if list?.window == nil { covered = true }
    }

    func rowCame() {
        guard covered else { return }
        covered = false
        guard let row, PadConditions.shared.hardwareKeyboard else { return }
        // Asked for until it is there: a request as the page still slides away is refused, and the list may be in no
        // window for a moment
        givingBack?.cancel()
        givingBack = Task {
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                guard let list, list.window != nil, let system = UIFocusSystem.focusSystem(for: list) else { continue }
                // Or in a field the player has gone to meanwhile
                if let at = system.focusedItem as? UIView, at.isDescendant(of: list) || at.isFirstResponder { return }
                if let cell = list.cellForItem(at: row) { system.requestFocusUpdate(to: cell) }
            }
        }
    }
}
