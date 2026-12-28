import SwiftUI
import UIKit

extension View {
    /// Names the window after `title`, where the menu bar's Window menu and the app switcher list an iPad's windows, or
    /// leaves it the name SwiftUI gives it. SwiftUI takes the list's title for that, though the game beside it has the
    /// window.
    func windowTitle(_ title: String?) -> some View {
        background(WindowTitle(title: title).accessibilityHidden(true))
    }
}

private struct WindowTitle: UIViewRepresentable {
    let title: String?

    func makeUIView(context: Context) -> TitleView { TitleView() }

    func updateUIView(_ view: TitleView, context: Context) { view.title = title }

    final class TitleView: UIView {
        var title: String? {
            didSet { name() }
        }
        /// What SwiftUI had given it, for when no game is shown
        private var given: String?
        /// The game's, as this last gave it
        private var ours: String?
        private var watched: NSKeyValueObservation?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("made in code alone") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // SwiftUI names it again as the list's title changes
            watched = window?.windowScene?.observe(\.title) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.name() }
            }
            name()
        }

        private func name() {
            guard let scene = window?.windowScene else { return }
            let current: String? = scene.title
            if current != ours { given = current }
            let wanted = title ?? given
            ours = title
            if current != wanted { scene.title = wanted }
        }
    }
}
