import UIKit

/// A probe, never to merge: shows what the first responder is, for a UI test to read
@MainActor
enum CaretProbe {
    static var given = 0
    fileprivate static weak var found: UIResponder?
    private static var window: UIWindow?
    private static var timer: Timer?

    static func first() -> UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.caretProbeFound), to: nil, from: nil, for: nil)
        return found
    }

    static func show() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            MainActor.assumeIsolated { tell() }
        }
    }

    private static func tell() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        if window == nil {
            let made = UIWindow(windowScene: scene)
            made.windowLevel = .statusBar + 1
            made.isUserInteractionEnabled = false
            let label = UILabel(frame: CGRect(x: 0, y: 40, width: 390, height: 60))
            label.numberOfLines = 4
            label.font = .systemFont(ofSize: 9)
            label.textColor = .red
            label.accessibilityIdentifier = "caretProbe"
            made.addSubview(label)
            made.isHidden = false
            window = made
        }
        let responder = first()
        let owner = (responder as? UIView)?.window ?? (responder as? UIViewController)?.view.window
        let under = (responder as? UIView)?.superview.map { String(describing: type(of: $0)).prefix(40) } ?? "-"
        let isFirst = responder?.isFirstResponder == true
        let text =
            "R \(responder.map { String(describing: type(of: $0)).prefix(60) } ?? "none") first \(isFirst) in \(under)"
            + " key \(owner?.isKeyWindow == true) hw \(PadConditions.shared.hardwareKeyboard) given \(given)"
        (window?.subviews.first as? UILabel)?.text = text
    }
}

extension UIResponder {
    @objc func caretProbeFound() { CaretProbe.found = self }
}
