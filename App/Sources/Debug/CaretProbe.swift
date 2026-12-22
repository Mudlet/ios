import GameController
import SwiftUI
import UIKit

/// A probe, never merged: what becomes of the caret's request for the focus
@MainActor @Observable
final class CaretProbe {
    static let shared = CaretProbe()
    static var mode: String { UserDefaults.standard.string(forKey: "caretProbe") ?? "" }
    private(set) var log = ""
    private let start = Date()

    private init() {
        let names: [(String, Notification.Name)] = [
            ("kbConnect", .GCKeyboardDidConnect), ("kbDisconnect", .GCKeyboardDidDisconnect),
            ("softShow", UIResponder.keyboardWillShowNotification),
            ("softHide", UIResponder.keyboardWillHideNotification),
            ("focusMoved", UIFocusSystem.didUpdateNotification),
            ("focusFailed", UIFocusSystem.movementDidFailNotification),
        ]
        for (label, name) in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CaretProbe.shared.note(label) }
            }
        }
    }

    func note(_ what: String) {
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        log += "\(ms) \(what) [kb \(GCKeyboard.coalesced != nil ? 1 : 0) fr \(Self.responder) fi \(Self.focused)]; "
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    private static var focused: String {
        guard let window, let system = UIFocusSystem.focusSystem(for: window) else { return "nosystem" }
        return system.focusedItem.map { String(String(describing: type(of: $0)).prefix(30)) } ?? "none"
    }

    private static var responder: String {
        func find(_ view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        return window.flatMap(find).map { String(String(describing: type(of: $0)).prefix(30)) } ?? "none"
    }

    static func resign() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct CaretProbeText: View {
    var body: some View {
        Text(verbatim: CaretProbe.shared.log).font(.system(size: 6)).lineLimit(1)
            .accessibilityIdentifier("caretProbe")
            .accessibilityLabel(Text(verbatim: CaretProbe.shared.log))
    }
}

/// Takes the keys as the first responder, with no focus system in it
struct CaretProbeCatcher: UIViewRepresentable {
    let active: Bool

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ view: Catcher, context: Context) {
        guard active, !view.isFirstResponder else { return }
        DispatchQueue.main.async {
            let became = view.becomeFirstResponder()
            CaretProbe.shared.note("catcher became \(became)")
        }
    }

    final class Catcher: UIView {
        override var canBecomeFirstResponder: Bool { true }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses { CaretProbe.shared.note("press \(press.key?.keyCode.rawValue ?? -1)") }
        }
    }
}
