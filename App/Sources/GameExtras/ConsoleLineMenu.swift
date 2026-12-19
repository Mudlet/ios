import SwiftUI
import UIKit

/// The menu of a line of the main console: Copy line, Share and Search the text. A right click with a mouse or
/// trackpad opens it, as desktop's console opens its own menu off a link (`RightClick.lineMenu`), and so does a long
/// press, as on Android, where a long press does what a right click does. VoiceOver has Copy line as an action of the
/// line. A blank line has none, as on Android: there is nothing on it to copy.
struct ConsoleLineMenu: ViewModifier {
    let text: String
    let onSearch: () -> Void

    /// Whether a line of text has the menu: Kotlin's isNotBlank, as Android's line has its actions
    static func offered(for text: String) -> Bool {
        !text.allSatisfy(\.isWhitespace)
    }

    func body(content: Content) -> some View {
        if Self.offered(for: text) {
            // The row's width, so a right click past the end of a short line is still the line's, as on the desktop
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .contextMenu {
                    Items(text: text, onSearch: onSearch)
                }
                .accessibilityAction(named: Text(.consoleCopyLine)) { Self.copy(text) }
        } else {
            content
        }
    }

    static func copy(_ text: String) {
        UIPasteboard.general.string = text
    }

    /// The line's items, for a menu that holds a line's links' menus too
    struct Items: View {
        let text: String
        let onSearch: () -> Void

        var body: some View {
            Button {
                ConsoleLineMenu.copy(text)
            } label: {
                Label {
                    Text(.consoleCopyLine)
                } icon: {
                    Image(systemName: "doc.on.doc")
                }
            }
            ShareLink(item: text)
            Button(action: onSearch) {
                Label {
                    Text(.searchOpen)
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
            }
        }
    }
}

extension View {
    /// The line's menu (ConsoleLineMenu) for a line of the main console that reads text
    func consoleLineMenu(_ text: String, onSearch: @escaping () -> Void) -> some View {
        modifier(ConsoleLineMenu(text: text, onSearch: onSearch))
    }
}
