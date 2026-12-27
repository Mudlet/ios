import SwiftUI
import UIKit

/// Room at a page's foot for as much of the keys over the keyboard (`LuaKeysBar`) as iOS leaves out of what it says the
/// keyboard covers: iOS 26 made room for the keyboard alone, and the cursor's line and the notices came under the keys
/// (run 52110453989). None where it counts them, or while they are not up. It goes under everything else at the foot, as
/// it is measured from there.
struct LuaKeysGap: View {
    @State private var height: CGFloat = 0

    var body: some View {
        Color.clear
            .frame(height: height)
            .overlay(alignment: .bottom) { LuaKeysGapProbe(height: $height).frame(height: 0) }
            // Once the page is laid out with it, or the cursor's line would be looked for in the room there was
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { old, new in
                // Not as a page comes up beside the one typed in
                guard old != new else { return }
                NotificationCenter.default.post(name: .luaKeysGapMade, object: nil)
            }
            // The page's foot may still be on its way as the keyboard says it is up, and a view that is only moved is
            // not laid out again
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).maxY
            } action: { _ in
                NotificationCenter.default.post(name: .luaKeysMoved, object: nil)
            }
            .accessibilityHidden(true)
    }
}

extension Notification.Name {
    /// The keys over the keyboard came, went or changed their height; from the bar
    static let luaKeysMoved = Notification.Name("luaKeysMoved")
    /// A page has made room for them, where the cursor's line may be out of sight now
    static let luaKeysGapMade = Notification.Name("luaKeysGapMade")
}

private struct LuaKeysGapProbe: UIViewRepresentable {
    @Binding var height: CGFloat

    func makeUIView(context: Context) -> ProbeView { ProbeView() }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.found = { gap in
            if abs(gap - height) > 0.5 { height = gap }
        }
    }

    /// A line at the page's foot, which the page's room for the keyboard moves
    final class ProbeView: UIView {
        var found: (CGFloat) -> Void = { _ in }

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            for name in [
                UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification,
                UIResponder.keyboardDidHideNotification, .luaKeysMoved,
            ] {
                NotificationCenter.default.addObserver(self, selector: #selector(measureSoon), name: name, object: nil)
            }
        }

        required init?(coder: NSCoder) { nil }

        // The page's foot moves with the keyboard, and so this is laid out again
        override func layoutSubviews() {
            super.layoutSubviews()
            measureSoon()
        }

        // The keys may have gone while a page over this one had it out of the window
        override func didMoveToWindow() {
            super.didMoveToWindow()
            measureSoon()
        }

        // Not within the page's own layout, which a change of its height would start again
        @objc private func measureSoon() {
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        private func measure() {
            guard let window else { return }
            guard let keys = LuaKeysBar.place else {
                found(0)
                return
            }
            // On the screen, as the keyboard is in a window of its own
            let foot = convert(CGPoint(x: 0, y: bounds.maxY), to: window.screen.coordinateSpace).y
            // Under the keys' own foot it is still on its way there, or the keyboard is one that floats over the page
            found(foot > keys.maxY + 1 ? 0 : max(0, foot - keys.minY))
        }
    }
}
