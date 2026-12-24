import UIKit

/// A hardware keyboard's keys while the game switcher is up. A popover leaves them with the field typed in under it, so
/// the switcher's list would have no arrows, Return or Delete, and its Close no Esc: `lend` takes them from the field as
/// the switcher opens, and `giveBack` returns them to that field, as it was, once the switcher has gone.
@MainActor
final class SwitcherKeyboard {
    private weak var field: (UIView & UITextInput)?
    private var selection: UITextRange?
    /// The game shown as the switcher opened
    private var game: String?

    func lend(from cover: CoverProbe, game: String?) {
        forget()
        // With the on-screen keyboard alone, the field and it stay as they were under the switcher
        guard PadConditions.shared.hardwareKeyboard, let typing = cover.typingInWindow as? UIView & UITextInput
        else { return }
        field = typing
        selection = typing.selectedTextRange
        self.game = game
        typing.resignFirstResponder()
    }

    /// The player goes elsewhere from the switcher
    func forget() {
        field = nil
        selection = nil
        game = nil
    }

    /// Whether the field typed in went with its game while the switcher was up, and another game shows
    func isForAnother(than front: String?) -> Bool {
        guard let game, let front else { return false }
        return game != front && field?.window == nil
    }

    /// Asks until the field keeps the focus, as `GameView.giveLineFocus` does: one asked for while the switcher is
    /// still leaving is dropped. Not once the field's screen has gone, or another field is typed in.
    func giveBack(over cover: CoverProbe) {
        guard let field else { return }
        let selection = selection
        forget()
        Task {
            var looksHeld = 0
            for _ in 0..<20 where looksHeld < 2 {
                guard field.window != nil else { return }
                if field.isFirstResponder {
                    looksHeld += 1
                } else if !cover.covered {
                    guard cover.typingInWindow == nil else { return }
                    looksHeld = 0
                    if field.becomeFirstResponder() { restore(selection, in: field) }
                }
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
        }
    }

    private func restore(_ selection: UITextRange?, in field: UIView & UITextInput) {
        // A secure field is emptied by the first key after the focus comes to it: this is that key, over the text it has
        if let secure = field as? UITextField, secure.isSecureTextEntry, let secret = secure.text, !secret.isEmpty {
            secure.selectAll(nil)
            secure.insertText(secret)
        } else if let selection {
            field.selectedTextRange = selection
        }
    }
}
