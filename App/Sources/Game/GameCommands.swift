import MudletCore
import SwiftUI

/// The game shown in the focused window, for the app's Game menu.
struct GameScreenActions {
    let game: GameSession
    let profile: Profile?
    /// Opens the search bar, or puts the focus back in its field
    let search: () -> Void
    /// The open games, in the order opened
    var games: [String] = []
    /// Those Control+Tab and Control+Shift+Tab go past (`AppEngine.loadingGames`)
    var loading: Set<String> = []
    var showGames: () -> Void = {}
    /// Brings an open game to the front, its title coming in from the side it lies on
    var switchTo: (String) -> Void = { _ in }
    var openScripts: () -> Void = {}
    /// The game's settings and the app's
    var openSettings: () -> Void = {}
    /// Whether something is presented over the game screen (`CoverProbe`), read as an item's action runs
    var covered: () -> Bool = { false }
    /// The game's caret key, none while the map is in front, which keeps no caret
    var caretKey: CaretKey = .none
}

/// The start screen in the focused window, while it is in view, for the app's Game menu
struct StartScreenActions {
    let addGame: () -> Void
    /// nil while an import is read or written
    let importProfile: (() -> Void)?
}

/// Opens Help and about over the screen in the focused window that has the focus, for the app's Help menu
struct AboutAction {
    let open: () -> Void
    /// A binding of the game's takes Help's key there
    var keyBound = false
}

extension FocusedValues {
    @Entry var gameScreen: GameScreenActions?
    @Entry var startScreen: StartScreenActions?
    /// Opens Help and about over the start screen or the game screen, whichever has the focus: each presents its own
    @Entry var openAbout: AboutAction?
    /// True while the game screen that gives openAbout has the script library or the package manager over it, where
    /// About cannot show
    @Entry var aboutBlocked: Bool?
}

/// Search and the game screen's keys, desktop Mudlet's on macOS (`GameShortcuts`), in the app's menu: a shortcut on a
/// button inside the game screen's toolbar menu is only there while that menu is open, and one on a button no one sees
/// may not be taken at all.
struct GameCommands: Commands {
    @FocusedValue(\.gameScreen) private var shown
    @FocusedValue(\.startScreen) private var start
    @FocusedValue(\.openAbout) private var openAbout
    @FocusedValue(\.aboutBlocked) private var aboutBlocked

    /// The game screen for an item's action: none while something is presented over it, as the keys are then for what
    /// is in front, and a sheet asked for under it would not be shown. Read as the action runs, as UIKit tells no one
    /// of a presentation, so the items stay enabled.
    private var acting: GameScreenActions? {
        shown?.covered() == true ? nil : shown
    }

    private var probeBound: Bool {
        switch UserDefaults.standard.string(forKey: "probeHelpKey") {
        case "always": false
        case "old": shown?.game.keyBindings.contains { $0 == GameShortcuts.binding(.help) } == true
        default: openAbout?.keyBound == true
        }
    }

    var body: some Commands {
        // The app's Help menu: one item for the start screen and the game screen, where a key on the game menu's item
        // would work only while that menu is open
        CommandGroup(replacing: .help) {
            Button {
                openAbout?.open()
            } label: {
                Text(.aboutTitle)
            }
            // A menu's key would beat the binding (`BoundKeys`)
            .keyboardShortcut(probeBound ? nil : .game(.help))
            .disabled(openAbout == nil || aboutBlocked == true)
        }
        // SwiftUI's: MudletCore has a CommandMenu of its own, the packages' commands
        SwiftUI.CommandMenu(Text(.gameMenu)) {
            // Disabled, not only without effect, where the start screen is out of view or has the script library over
            // it beside a game: Command-N is the library's there, and may be a script's key in the game
            Button {
                start?.addGame()
            } label: {
                Text(.profileAdd)
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(start == nil || aboutBlocked == true)
            Button {
                start?.importProfile?()
            } label: {
                Text(.profilesImport)
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(start?.importProfile == nil || aboutBlocked == true)
            Divider()
            Button {
                acting?.search()
            } label: {
                Text(.searchOpen)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(shown == nil)
            Button {
                acting.map { $0.game.reconnect(to: $0.profile) }
            } label: {
                Text(.gameReconnect)
            }
            .keyboardShortcut(.game(.reconnect))
            .disabled(shown == nil)
            Button {
                acting?.game.disconnect()
            } label: {
                Text(.gameDisconnect)
            }
            .keyboardShortcut(.game(.disconnect))
            .disabled(shown?.game.connectionState.canDisconnect != true)
            Button {
                acting?.openScripts()
            } label: {
                Text(.scriptsTitle)
            }
            .keyboardShortcut(.game(.scripts))
            .disabled(shown == nil)
            Button {
                acting?.openSettings()
            } label: {
                Text(.settingsTitle)
            }
            .keyboardShortcut(.game(.settings))
            .disabled(shown == nil)
            Divider()
            Button {
                acting?.showGames()
            } label: {
                Text(.gamesMenu)
            }
            .keyboardShortcut(.game(.games))
            .disabled(shown == nil)
            switches
        }
    }

    /// Control+Tab the next game and Control+Shift+Tab the previous, none past either end, and Command and a digit the
    /// game of that number
    @ViewBuilder private var switches: some View {
        if let shown {
            let sides = GameSides.around(shown.game.name, in: shown.games, skipping: shown.loading)
            if let next = sides.next {
                Button {
                    acting?.switchTo(next)
                } label: {
                    Text(.gameNext(next))
                }
                // Not while it is the game's caret key: a menu's key would beat the game screen's (`BoundKeys`)
                .keyboardShortcut(
                    GameShortcuts.list(caretKey: shown.caretKey).contains { $0.action == .nextGame }
                        ? KeyboardShortcut(.tab, modifiers: .control) : nil)
            }
            if let previous = sides.previous {
                Button {
                    acting?.switchTo(previous)
                } label: {
                    Text(.gamePrevious(previous))
                }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            }
            ForEach(Array(shown.games.prefix(9).enumerated()), id: \.element) { number, name in
                Button {
                    acting?.switchTo(name)
                } label: {
                    Text(verbatim: name)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(number + 1))), modifiers: .command)
            }
        }
    }
}
