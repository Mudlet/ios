/// What a keyboard shortcut on the game screen does.
public enum GameShortcut: Sendable, Hashable, CaseIterable {
    case scripts, settings, games, disconnect, reconnect
    case search, history, nextGame, previousGame, complete, earlierCommand, laterCommand, help, findRoom, caret
}

/// The game screen's keyboard shortcuts (Android's `ui/game/KeyboardShortcuts`). The main window's are desktop Mudlet's
/// on macOS (`mudlet.cpp`), where Qt's Control is Command, not Android's Alt ones: an iPad's keyboard is a Mac's, and
/// Option with a letter types there. As a QShortcut on the desktop, each beats a key binding on the same key. Desktop's
/// ⌘M (the map) and ⌘W (close the game) are left out: iPadOS 26's menu bar has them for Minimize and Close Window.
public enum GameShortcuts {
    public struct Shortcut: Sendable, Hashable {
        public let action: GameShortcut
        /// The key's HID usage, as `UIKey.keyCode` gives it
        public let usage: Int
        public let held: HardwareKeys.Held

        public init(action: GameShortcut, usage: Int, held: HardwareKeys.Held) {
            self.action = action
            self.usage = usage
            self.held = held
        }
    }

    private static func letter(_ c: Unicode.Scalar) -> Int { HardwareKeys.Usage.a + Int(c.value) - 0x61 }

    private static let main: [Shortcut] = [
        Shortcut(action: .scripts, usage: letter("e"), held: [.command]),
        Shortcut(action: .settings, usage: letter("p"), held: [.command]),
        Shortcut(action: .games, usage: letter("c"), held: [.command, .alt]),
        Shortcut(action: .disconnect, usage: letter("d"), held: [.command]),
        Shortcut(action: .reconnect, usage: letter("r"), held: [.command]),
    ]

    /// Which of the main window's shortcuts the key `usage` with exactly `held` is.
    public static func desktop(usage: Int, held: HardwareKeys.Held) -> GameShortcut? {
        main.first { $0.usage == usage && $0.held == held }?.action
    }

    /// The game, counted from 1, that Command and a digit from 1 to 9 brings to the front, as on the desktop.
    public static func gameNumber(usage: Int, held: HardwareKeys.Held) -> Int? {
        let digit = usage - HardwareKeys.Usage.one + 1
        return held == [.command] && (1...9).contains(digit) ? digit : nil
    }

    /// The shortcuts for the system's list of them (holding Command on an iPad). `caretKey` is the front game's, which
    /// the game screen takes before Tab's word completion and Control+Tab's game switching, so a key it takes is
    /// listed as the caret's alone.
    public static func list(caretKey: CaretKey) -> [Shortcut] {
        typealias Usage = HardwareKeys.Usage
        var items = main
        items.append(Shortcut(action: .search, usage: letter("f"), held: [.command]))
        // Control, not Command: Command+R reconnects, as on the desktop
        items.append(Shortcut(action: .history, usage: letter("r"), held: [.control]))
        if caretKey != .ctrlTab { items.append(Shortcut(action: .nextGame, usage: Usage.tab, held: [.control])) }
        // Control+Shift+Tab is Qt's Backtab, which no caret key is
        items.append(Shortcut(action: .previousGame, usage: Usage.tab, held: [.control, .shift]))
        if caretKey != .tab { items.append(Shortcut(action: .complete, usage: Usage.tab, held: [])) }
        items.append(Shortcut(action: .earlierCommand, usage: Usage.upArrow, held: []))
        items.append(Shortcut(action: .laterCommand, usage: Usage.downArrow, held: []))
        // The app's own. Not Command+?, which iPadOS keeps for its Help menu
        items.append(Shortcut(action: .help, usage: letter("h"), held: [.shift, .command]))
        // With the map beside the text, whose search has Command+F there as Android's Ctrl+F always is
        items.append(Shortcut(action: .findRoom, usage: letter("f"), held: [.command, .alt]))
        switch caretKey {
        case .none: break
        case .tab: items.append(Shortcut(action: .caret, usage: Usage.tab, held: []))
        case .ctrlTab: items.append(Shortcut(action: .caret, usage: Usage.tab, held: [.control]))
        case .f6: items.append(Shortcut(action: .caret, usage: Usage.f1 + 5, held: []))
        }
        return items
    }
}
