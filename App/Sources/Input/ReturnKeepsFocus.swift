import SwiftUI
import UIKit

extension View {
    /// Has Return on this text field, which has the keyboard while `focused`, call `perform` and leave it the keyboard.
    /// A SwiftUI field gives the focus up on Return, and one asked for again in `onSubmit` comes only after the
    /// keyboard has gone down: the console grows and shrinks again, and one scrolled back less than the keyboard's
    /// height finds itself at the newest line and follows it. `onSubmit` is still needed, for a field not found here.
    func returnKeepsFocus(_ focused: Bool, perform: @escaping () -> Void) -> some View {
        background(ReturnKeepsFocus(focused: focused, onReturn: perform).accessibilityHidden(true))
    }
}

private struct ReturnKeepsFocus: UIViewRepresentable {
    let focused: Bool
    let onReturn: () -> Void

    func makeCoordinator() -> ReturnDelegate { ReturnDelegate() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.focused = focused
        context.coordinator.onReturn = onReturn
        context.coordinator.attach()
    }

    static func dismantleUIView(_ view: UIView, coordinator: ReturnDelegate) {
        coordinator.detach()
    }
}

/// The delegate of the UIKit field behind a SwiftUI one: answers for Return, and hands SwiftUI's own the rest
@MainActor
private final class ReturnDelegate: NSObject, UITextFieldDelegate {
    var focused = false
    var onReturn: () -> Void = {}
    /// The field that last began editing, which is this one's once SwiftUI says it has the focus: either can come first
    private weak var begun: UITextField?
    private weak var field: UITextField?
    // UIKit asks for it on the main thread, through methods of NSObject's that belong to no actor
    nonisolated(unsafe) private weak var swiftUIs: (any UITextFieldDelegate)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(began), name: UITextField.textDidBeginEditingNotification, object: nil)
    }

    @objc private func began(_ notification: Notification) {
        begun = notification.object as? UITextField
        attach()
    }

    func attach() {
        guard focused, let begun, begun.isFirstResponder, begun.delegate !== self else { return }
        detach()
        field = begun
        swiftUIs = begun.delegate
        begun.delegate = self
    }

    func detach() {
        if let field, field.delegate === self { field.delegate = swiftUIs }
        field = nil
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard focused else { return swiftUIs?.textFieldShouldReturn?(textField) ?? true }
        onReturn()
        return false
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || swiftUIs?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? { swiftUIs }
}
