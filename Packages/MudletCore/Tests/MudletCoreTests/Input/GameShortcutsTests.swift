import Testing

@testable import MudletCore

// The game screen's keyboard shortcuts: Android's KeyboardShortcuts, with desktop Mudlet's macOS keys in place of
// its Alt ones
@Suite struct GameShortcutsTests {
    private typealias Usage = HardwareKeys.Usage

    private func letter(_ c: Unicode.Scalar) -> Int { Usage.a + Int(c.value) - 0x61 }

    @Test func theMainWindowsKeysAreDesktopMudletsOnMacOS() {
        // mudlet.cpp's Q_OS_MACOS sequences, where Qt's CTRL is Command
        #expect(GameShortcuts.desktop(usage: letter("e"), held: [.command]) == .scripts)
        #expect(GameShortcuts.desktop(usage: letter("p"), held: [.command]) == .settings)
        #expect(GameShortcuts.desktop(usage: letter("c"), held: [.command, .alt]) == .games)
        #expect(GameShortcuts.desktop(usage: letter("d"), held: [.command]) == .disconnect)
        #expect(GameShortcuts.desktop(usage: letter("r"), held: [.command]) == .reconnect)
    }

    @Test func iPadOSKeepsCommandMAndCommandW() {
        // iPadOS 26's menu bar has them for Minimize and Close Window; the map and closing a game are in the game menu
        #expect(GameShortcuts.desktop(usage: letter("m"), held: [.command]) == nil)
        #expect(GameShortcuts.desktop(usage: letter("w"), held: [.command]) == nil)
        for caretKey in CaretKey.allCases {
            let keys = GameShortcuts.list(caretKey: caretKey).filter { $0.held == [.command] }.map(\.usage)
            #expect(!keys.contains(letter("m")) && !keys.contains(letter("w")))
        }
    }

    @Test func onlyTheExactKeysHeldTakeAShortcut() {
        #expect(GameShortcuts.desktop(usage: letter("e"), held: []) == nil, "a plain e types")
        #expect(
            GameShortcuts.desktop(usage: letter("e"), held: [.alt]) == nil, "Option+E is the acute accent's dead key")
        #expect(GameShortcuts.desktop(usage: letter("e"), held: [.command, .shift]) == nil)
        #expect(GameShortcuts.desktop(usage: letter("c"), held: [.command]) == nil, "Command+C copies")
        #expect(GameShortcuts.desktop(usage: letter("r"), held: [.control]) == nil, "Control+R is the history")
        #expect(GameShortcuts.desktop(usage: letter("x"), held: [.command]) == nil)
    }

    @Test func commandAndADigitBringsThatGameToTheFront() {
        #expect(GameShortcuts.gameNumber(usage: Usage.one, held: [.command]) == 1)
        #expect(GameShortcuts.gameNumber(usage: Usage.one + 8, held: [.command]) == 9)
        #expect(GameShortcuts.gameNumber(usage: Usage.one + 9, held: [.command]) == nil, "0 is no game")
        #expect(GameShortcuts.gameNumber(usage: Usage.one, held: []) == nil)
        #expect(GameShortcuts.gameNumber(usage: Usage.one, held: [.command, .shift]) == nil)
    }

    private func actions(_ caretKey: CaretKey) -> [GameShortcut] {
        GameShortcuts.list(caretKey: caretKey).map(\.action)
    }

    private func shortcut(_ action: GameShortcut, _ caretKey: CaretKey) -> GameShortcuts.Shortcut? {
        GameShortcuts.list(caretKey: caretKey).first { $0.action == action }
    }

    @Test func theListHasEachShortcutOnceInAndroidsOrder() {
        #expect(
            actions(.none) == [
                .scripts, .settings, .games, .disconnect, .reconnect, .search, .history, .nextGame,
                .previousGame, .complete, .earlierCommand, .laterCommand, .help, .findRoom,
            ])
        #expect(shortcut(.search, .none) == .init(action: .search, usage: letter("f"), held: [.command]))
        #expect(shortcut(.history, .none) == .init(action: .history, usage: letter("r"), held: [.control]))
        #expect(shortcut(.nextGame, .none) == .init(action: .nextGame, usage: Usage.tab, held: [.control]))
        #expect(
            shortcut(.previousGame, .none) == .init(action: .previousGame, usage: Usage.tab, held: [.control, .shift]))
        #expect(shortcut(.complete, .none) == .init(action: .complete, usage: Usage.tab, held: []))
        #expect(shortcut(.earlierCommand, .none) == .init(action: .earlierCommand, usage: Usage.upArrow, held: []))
        #expect(shortcut(.laterCommand, .none) == .init(action: .laterCommand, usage: Usage.downArrow, held: []))
        #expect(shortcut(.help, .none) == .init(action: .help, usage: letter("h"), held: [.shift, .command]))
        #expect(shortcut(.findRoom, .none) == .init(action: .findRoom, usage: letter("f"), held: [.command, .alt]))
    }

    @Test func aKeyTheCaretTakesIsListedAsTheCaretsAlone() {
        #expect(!actions(.tab).contains(.complete))
        #expect(shortcut(.caret, .tab) == .init(action: .caret, usage: Usage.tab, held: []))
        #expect(!actions(.ctrlTab).contains(.nextGame))
        // Control+Shift+Tab is Qt's Backtab, which the caret key does not take: it still goes to the game before
        let ctrlShiftTab = HardwareKeys.of(usage: Usage.tab, held: [.control, .shift], shifted: "\t")
        #expect(!HardwareKeys.caretKeyMatches(.ctrlTab, ctrlShiftTab))
        let previous = GameShortcuts.Shortcut(action: .previousGame, usage: Usage.tab, held: [.control, .shift])
        #expect(shortcut(.previousGame, .ctrlTab) == previous)
        #expect(shortcut(.caret, .ctrlTab) == .init(action: .caret, usage: Usage.tab, held: [.control]))
        #expect(actions(.f6).contains(.complete) && actions(.f6).contains(.nextGame))
        #expect(shortcut(.caret, .f6) == .init(action: .caret, usage: Usage.f1 + 5, held: []))
        #expect(!actions(.none).contains(.caret))
    }

    @Test func noTwoShortcutsShareAKey() {
        for caretKey in CaretKey.allCases {
            let keys = GameShortcuts.list(caretKey: caretKey).map { "\($0.usage) \($0.held.rawValue)" }
            #expect(Set(keys).count == keys.count, "\(caretKey)")
        }
    }
}
