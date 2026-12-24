import UIKit

/// A hardware keyboard's keys while the game switcher is up. A popover leaves them with the field typed in under it, so
/// the switcher's list would have no arrows, Return or Delete, and its Close no Esc: `lend` takes them from the field as
/// the switcher opens, and `giveBack` returns them to that field, as it was, once the switcher has gone.
@MainActor
final class SwitcherKeyboard {
    private struct Loan {
        weak var field: (UIView & UITextInput)?
        let text: String?
        /// In UTF-16 units: a field makes its positions anew as its text is put in again
        let selected: Range<Int>?
    }

    private var loan: Loan?
    private var givingBack: Task<Void, Never>?

    /// Whether the field went while the switcher was up, as with its game closed there, or a password asked for in the
    /// line's place
    var fieldGone: Bool { loan.map { $0.field?.window == nil } ?? false }

    func lend(from cover: CoverProbe) {
        givingBack?.cancel()
        givingBack = nil
        // With the on-screen keyboard alone, the field and it stay as they were under the switcher
        guard PadConditions.shared.hardwareKeyboard else {
            loan = nil
            return
        }
        // None yet where the switcher opens again before the field had the keys back: they are still owed to it
        guard let field = cover.typingInWindow as? UIView & UITextInput else { return }
        let selected = field.selectedTextRange.map {
            field.offset(from: field.beginningOfDocument, to: $0.start)
                ..< field.offset(from: field.beginningOfDocument, to: $0.end)
        }
        loan = Loan(field: field, text: Self.text(of: field), selected: selected)
        field.resignFirstResponder()
    }

    /// The player goes elsewhere from the switcher
    func forget() {
        givingBack?.cancel()
        givingBack = nil
        loan = nil
    }

    /// Asks until the field keeps the focus, as `GameView.giveLineFocus` does: one asked for while the switcher is
    /// still leaving is dropped. Not once the field's screen has gone, or another field is typed in.
    func giveBack(over cover: CoverProbe) {
        guard let loan else { return }
        givingBack = Task {
            var looksHeld = 0
            for _ in 0..<20 where looksHeld < 2 {
                guard let field = loan.field, field.window != nil else { break }
                if field.isFirstResponder {
                    looksHeld += 1
                } else if !cover.covered {
                    guard cover.typingInWindow == nil else { break }
                    looksHeld = 0
                    if field.becomeFirstResponder() { Self.restore(loan, in: field) }
                }
                // Cancelled by the next opening, which the loan is then for
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
            self.loan = nil
        }
    }

    private static func restore(_ loan: Loan, in field: UIView & UITextInput) {
        // A script may have put its own line there meanwhile, with the cursor where that belongs
        guard let text = loan.text, text == self.text(of: field) else { return }
        // A secure field is emptied by the first key after the focus comes to it: this is that key, over the text it has
        if let secure = field as? UITextField, secure.isSecureTextEntry, !text.isEmpty {
            secure.selectAll(nil)
            secure.insertText(text)
        }
        guard let selected = loan.selected,
            let start = field.position(from: field.beginningOfDocument, offset: selected.lowerBound),
            let end = field.position(from: start, offset: selected.count)
        else { return }
        field.selectedTextRange = field.textRange(from: start, to: end)
    }

    private static func text(of field: UIView) -> String? {
        (field as? UITextField)?.text ?? (field as? UITextView)?.text
    }
}
