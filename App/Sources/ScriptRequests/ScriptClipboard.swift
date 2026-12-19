import UIKit

/// The device's clipboard as a game script's getClipboardText() and setClipboardText() use it. IEngineHost is called on
/// the main actor, where UIPasteboard is used, so nothing here waits for another thread. The text is the player's or
/// the script's: it is never logged.
@MainActor
enum ScriptClipboard {
    /// The clipboard's text, or empty when it holds none or the player did not let the app paste
    static func text() -> String {
        // hasStrings asks no permission; reading the string may show iOS's paste prompt
        UIPasteboard.general.hasStrings ? UIPasteboard.general.string ?? "" : ""
    }

    static func setText(_ text: String) {
        UIPasteboard.general.string = text
    }
}
