import MudletCore
import SwiftUI

/// The game shown in the focused window, for the app's Game menu.
struct GameScreenActions {
    let game: GameSession
    let profile: Profile?
    /// Opens the search bar, or puts the focus back in its field
    let search: () -> Void
}

extension FocusedValues {
    @Entry var gameScreen: GameScreenActions?
}

/// Search, Reconnect and Disconnect on desktop Mudlet's keys, in the app's menu: a shortcut on a button inside the game
/// screen's toolbar menu is only there while that menu is open.
struct GameCommands: Commands {
    @FocusedValue(\.gameScreen) private var shown

    var body: some Commands {
        // SwiftUI's: MudletCore has a CommandMenu of its own, the packages' commands
        SwiftUI.CommandMenu(Text(.gameMenu)) {
            Button {
                shown?.search()
            } label: {
                Text(.searchOpen)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(shown == nil)
            Button {
                shown?.game.reconnect(to: shown?.profile)
            } label: {
                Text(.gameReconnect)
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(shown == nil)
            Button {
                shown?.game.disconnect()
            } label: {
                Text(.gameDisconnect)
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(shown == nil || shown?.game.connection == .disconnected)
        }
    }
}
