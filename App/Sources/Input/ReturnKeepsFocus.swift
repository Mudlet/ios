import SwiftUI
import UIKit

extension View {
    /// Has Return on this text field, which has the keyboard while `focused`, call `perform` and leave it the keyboard.
    /// A SwiftUI field gives the focus up on Return, and one asked for again in `onSubmit` comes only after the
    /// keyboard has gone down: the console grows and shrinks again, and one scrolled back less than the keyboard's
    /// height finds itself at the newest line and follows it. `onSubmit` is still needed, for a field not found here.
    /// `secure` says that the field is a `SecureField`, and `line` is given the field while it has the keyboard.
    func returnKeepsFocus(
        _ focused: Bool, secure: Bool = false, line: FieldOfLine, perform: @escaping () -> Void
    ) -> some View {
        background(
            ReturnKeepsFocus(focused: focused, secure: secure, line: line, onReturn: perform).accessibilityHidden(true))
    }
}

/// The UIKit field behind a SwiftUI one while it has the keyboard, for what replaces its text. SwiftUI leaves the field
/// as it is when its text was typed and replaced within one update, as a fast Return's or Tab's is, and the next key
/// would join what was typed.
@MainActor
final class FieldOfLine {
    fileprivate(set) weak var field: UITextField?

    /// Puts the text in the field, with its cursor at the end or this much of it selected, in UTF-16 units
    func hold(_ text: String, selected: Range<Int>? = nil) {
        guard let field else { return }
        if field.text != text { field.text = text }
        guard let selected,
            let start = field.position(from: field.beginningOfDocument, offset: selected.lowerBound),
            let end = field.position(from: start, offset: selected.count)
        else { return }
        field.selectedTextRange = field.textRange(from: start, to: end)
    }
}

private struct ReturnKeepsFocus: UIViewRepresentable {
    let focused: Bool
    let secure: Bool
    let line: FieldOfLine
    let onReturn: () -> Void

    func makeCoordinator() -> ReturnDelegate { ReturnDelegate(secure: secure) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        context.coordinator.behind = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.focused = focused
        context.coordinator.line = line
        context.coordinator.onReturn = onReturn
        if focused { context.coordinator.attach() } else { context.coordinator.detach() }
    }

    static func dismantleUIView(_ view: UIView, coordinator: ReturnDelegate) {
        coordinator.end()
    }
}

/// The delegate of the UIKit field behind a SwiftUI one: answers for Return, and hands SwiftUI's own the rest
@MainActor
final class ReturnDelegate: NSObject, UITextFieldDelegate {
    private let secure: Bool
    var focused = false
    /// The line of the game in front, which another takes the place of while the field stays
    var line: FieldOfLine? {
        didSet {
            guard line !== oldValue else { return }
            if oldValue?.field === field { oldValue?.field = nil }
            line?.field = field
        }
    }
    var onReturn: () -> Void = {}
    /// The view behind this one's field, which tells it from the others, also those of another window
    weak var behind: UIView?
    /// This window's field that last began editing, which is this one's once SwiftUI says it has the focus: either can come first
    private weak var begun: UITextField?
    private weak var field: UITextField?
    // UIKit asks for it on the main thread, through methods of NSObject's that belong to no actor
    // Held while it is stood in for: UIKit calls what it answered to when set, though SwiftUI may have let it go
    nonisolated(unsafe) private var swiftUIs: (any UITextFieldDelegate)?

    init(secure: Bool) {
        self.secure = secure
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(began), name: UITextField.textDidBeginEditingNotification, object: nil)
    }

    @objc private func began(_ notification: Notification) {
        let field = notification.object as? UITextField
        // Each window has a field with its focus: another's beginning takes nothing from this one's
        if let window = behind?.window, field?.window !== window { return }
        begun = field
        attach()
    }

    func attach() {
        guard focused, let begun, isOwn(begun), begun.isFirstResponder, begun.delegate !== self else { return }
        detach()
        field = begun
        swiftUIs = begun.delegate
        begun.delegate = self
        line?.field = begun
    }

    private func isOwn(_ other: UITextField) -> Bool {
        // The password's field takes the line's place, and can begin while the line still has the focus here
        guard let behind, let window = behind.window, other.window === window, other.isSecureTextEntry == secure
        else { return false }
        return other.bounds.contains(other.convert(CGPoint(x: behind.bounds.midX, y: behind.bounds.midY), from: behind))
    }

    func detach() {
        if let field, field.delegate === self { field.delegate = swiftUIs }
        // Another view of the line may have its field there already
        if line?.field === field { line?.field = nil }
        field = nil
        swiftUIs = nil
    }

    /// This one's field is gone: whichever begins next is another's
    func end() {
        focused = false
        detach()
        NotificationCenter.default.removeObserver(self)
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
