import UIKit

/// A hardware keyboard's keys while the game switcher is up. A popover leaves them with the field typed in under it, so
/// the switcher's list would have no arrows, Return or Delete, and its Close no Esc: `lend` takes them from the field as
/// the switcher opens, and `giveBack` returns them to that field, as it was, once the switcher has gone. The console's
/// caret, which has them on an iPad with no field typed in, gives them up for good: `giveBack` calls `gone` for it.
@MainActor @Observable
final class SwitcherKeyboard {
    private struct Loan {
        /// None where the console's caret had the keys
        weak var field: (UIView & UITextInput)?
        let fromCaret: Bool
        let text: String?
        /// In UTF-16 units: a field makes its positions anew as its text is put in again
        let selected: Range<Int>?
        /// It is the search of the start screen's list, beside the game
        let inList: Bool
        /// VoiceOver ran as the keys were taken: turned on only since, its place on the screen stays where it is
        let voiceOver: Bool
    }

    private var loan: Loan?
    @ObservationIgnored private var givingBack: Task<Void, Never>?

    /// Whether a field is still to have its keys back, or the line the caret's
    var owed: Bool { loan != nil }

    /// Whether the keys are the console's caret's, which has ended: no field is to have them back
    var owesCaret: Bool { loan?.fromCaret == true }

    /// Whether `field` is the one to have them back
    func owes(_ field: UIView?) -> Bool { field != nil && loan?.field === field }

    func lend(from cover: CoverProbe, listShown: Bool) {
        givingBack?.cancel()
        givingBack = nil
        // With the on-screen keyboard alone, the field and it stay as they were under the switcher
        guard PadConditions.shared.hardwareKeyboard else {
            loan = nil
            return
        }
        // None yet where the switcher opens again before the field had the keys back: they are still owed to it
        guard let keys = cover.keysInWindow else { return }
        guard let field = keys as? UIView & UITextInput else {
            lendCaret()
            keys.giveKeysUp()
            return
        }
        let selected = field.selectedTextRange.map { range in
            let start = field.offset(from: field.beginningOfDocument, to: range.start)
            return start..<start + field.offset(from: range.start, to: range.end)
        }
        loan = Loan(
            field: field, fromCaret: false, text: Self.text(of: field), selected: selected,
            inList: listShown && field is UISearchTextField,
            voiceOver: UIAccessibility.isVoiceOverRunning)
        field.resignFirstResponder()
    }

    /// The console's caret has given its keys up, or lost them to what came over it
    func lendCaret() {
        loan = Loan(
            field: nil, fromCaret: true, text: nil, selected: nil, inList: false,
            voiceOver: UIAccessibility.isVoiceOverRunning)
    }

    /// The field of the game that `other` took the keys from has them back from this instead, unless one waits here
    func takeOver(_ other: SwitcherKeyboard) {
        guard let loan = other.loan, !loan.inList, self.loan?.field == nil else { return }
        forget()
        self.loan = loan
    }

    /// Another screen comes up before the field had the keys back: they are owed to it until that has gone
    func hold() {
        givingBack?.cancel()
        givingBack = nil
    }

    /// The player goes elsewhere from the switcher
    func forget() {
        givingBack?.cancel()
        givingBack = nil
        loan = nil
    }

    /// Once nothing covers the screen, as a field asked for before is refused, and until the field keeps the focus, as
    /// `GameView.giveLineFocus` does. Calls `gone` where the field has gone: with its game closed in the switcher, as a
    /// password is asked for in the line's place, or with the start screen's list; and for the caret's keys, which no
    /// field had. Waits while a game the player closed there is `closing`, as it would take the focus along as it goes,
    /// and while the field is disabled, as under the tour. A keyboard detached meanwhile, or asleep, has nothing given
    /// back, but with `always` a field's: under what covers it for longer it would have kept the focus.
    func giveBack(
        over cover: CoverProbe, listShown: Bool, always: Bool = false, closing: @escaping () -> Bool,
        gone: @escaping () -> Void
    ) {
        guard let loan else { return }
        givingBack?.cancel()
        givingBack = Task {
            if loan.fromCaret {
                // No field to wait with, under what covers the screen or as its game closes: the line would be that game's
                while cover.under || closing() {
                    guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                }
                // Not where another field was typed in meanwhile, nor without a hardware keyboard: the line would bring the
                // on-screen one up
                let keys = cover.keysInWindow
                if PadConditions.shared.hardwareKeyboard,
                    keys == nil || (keys as? KeysTaker.TakerView)?.takes == false,
                    loan.voiceOver || !UIAccessibility.isVoiceOverRunning
                {
                    gone()
                }
                self.loan = nil
                return
            }
            var held = 0
            var asked = 0
            while held < 2, asked < 20 {
                // Under what covers the whole screen the field is in no window, and is not gone
                if cover.exists, !cover.inWindow, loan.field != nil {
                    guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                    continue
                }
                guard let field = loan.field, field.window != nil, listShown || !loan.inList else {
                    gone()
                    break
                }
                guard loan.voiceOver || !UIAccessibility.isVoiceOverRunning else { break }
                // Detached meanwhile: the on-screen keyboard would come up over the text
                guard always || PadConditions.shared.hardwareKeyboard else { break }
                let disabled = (field as? UIControl)?.isEnabled == false || (field as? UITextView)?.isEditable == false
                if closing() || disabled {
                    held = 0
                } else if field.isFirstResponder {
                    held += 1
                } else if !cover.covered {
                    // Had and lost, or another typed in: the player has gone elsewhere
                    guard held == 0, cover.keysInWindow == nil else { break }
                    asked += 1
                    if field.becomeFirstResponder() { Self.restore(loan, in: field) }
                }
                try? await Task.sleep(for: .milliseconds(100))
                // By the next opening, which the loan is then for
                if Task.isCancelled { return }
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
