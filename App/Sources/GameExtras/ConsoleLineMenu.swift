import SwiftUI
import UIKit

/// What a line's menu does beyond copying and sharing, which the game screen gives
struct ConsoleLineActions {
    /// Opens the search of the game's text; nil where there is none, and the menu then leaves its item out, as the
    /// trigger's
    var search: (() -> Void)?
    /// Opens the page that makes a trigger from the line's text (Android's onMakeTrigger)
    var makeTrigger: ((String) -> Void)?
    /// Told as a line's context menu opens and closes
    var menuShown: (_ shown: Bool) -> Void = { _ in }
}

/// The menu of a line of the main console: Copy line, Share, Make a trigger from this line and Search the text. A right
/// click with a mouse or trackpad opens it, as desktop's console opens its own menu off a link (`RightClick.lineMenu`),
/// and so does a long press, as on Android, where a long press does what a right click does; with the console's caret,
/// Return opens its items in a popover. VoiceOver has Copy line and Make a trigger from this line as actions of the
/// line, as TalkBack has on Android. A blank line has none, as on Android: there is nothing on it to copy, and alone it
/// matches nothing.
struct ConsoleLineMenu: ViewModifier {
    let text: String
    let actions: ConsoleLineActions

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
                    Items(text: text, actions: actions)
                        .tells(actions.menuShown)
                }
                .accessibilityAction(named: Text(.consoleCopyLine)) { Self.copy(text) }
                .accessibilityActions {
                    if let makeTrigger = actions.makeTrigger {
                        Button {
                            makeTrigger(text)
                        } label: {
                            Text(.consoleMakeTrigger)
                        }
                    }
                }
        } else {
            content
        }
    }

    static func copy(_ text: String) {
        UIPasteboard.general.string = text
    }

    /// The line's items, for a menu that holds a line's links' menus too, or the caret's popover, which `done` closes,
    /// told whether the item takes the player elsewhere: to the search's field or the trigger's page
    struct Items: View {
        let text: String
        let actions: ConsoleLineActions
        var done: (_ leaving: Bool) -> Void = { _ in }

        var body: some View {
            Button {
                ConsoleLineMenu.copy(text)
                done(false)
            } label: {
                Label {
                    Text(.consoleCopyLine)
                } icon: {
                    Image(systemName: "doc.on.doc")
                }
            }
            ShareLink(item: text)
            if let makeTrigger = actions.makeTrigger {
                Button {
                    done(true)
                    makeTrigger(text)
                } label: {
                    Label {
                        Text(.consoleMakeTrigger)
                    } icon: {
                        Image(systemName: "bolt")
                    }
                }
            }
            if let search = actions.search {
                Button {
                    done(true)
                    search()
                } label: {
                    Label {
                        Text(.searchOpen)
                    } icon: {
                        Image(systemName: "magnifyingglass")
                    }
                }
            }
        }
    }
}

extension View {
    /// The line's menu (ConsoleLineMenu) for a line of the main console that reads text
    func consoleLineMenu(_ text: String, actions: ConsoleLineActions) -> some View {
        modifier(ConsoleLineMenu(text: text, actions: actions))
    }

    /// What a context menu holds, telling as the menu opens and closes
    func tells(_ shown: @escaping (Bool) -> Void) -> some View {
        onAppear { shown(true) }
            .onDisappear { shown(false) }
    }
}
