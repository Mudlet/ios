import Testing
@testable import MudletCore

/// The keyboard shortcuts of the commands packages added, from the text addCommand() took
struct CommandShortcutTests {
    private func shortcut(_ key: CommandShortcut.Key, _ held: HardwareKeys.Held) -> CommandShortcut {
        CommandShortcut(key: key, held: held)
    }

    @Test func readsQtsPortableTextInAnyCase() {
        #expect(CommandShortcut.of("Ctrl+E") == shortcut(.character("e"), [.control]))
        #expect(CommandShortcut.of("ctrl+shift+e") == shortcut(.character("e"), [.control, .shift]))
        #expect(CommandShortcut.of(" Meta+Alt+1 ") == shortcut(.character("1"), [.command, .alt]))
        #expect(CommandShortcut.of("CTRL+Up") == shortcut(.upArrow, [.control]))
        #expect(CommandShortcut.of("Ctrl+PgDown") == shortcut(.pageDown, [.control]))
        #expect(CommandShortcut.of("Meta+Esc") == shortcut(.escape, [.command]))
        #expect(CommandShortcut.of("Ctrl+Del") == shortcut(.deleteForward, [.control]))
        #expect(CommandShortcut.of("Ctrl+Backspace") == shortcut(.delete, [.control]))
        #expect(CommandShortcut.of("Ctrl+Space") == shortcut(.space, [.control]))
        #expect(CommandShortcut.of("Ctrl+Enter") == shortcut(.returnKey, [.control]))
        // The last '+' is the key where the text ends with two
        #expect(CommandShortcut.of("Ctrl++") == shortcut(.character("+"), [.control]))
        #expect(CommandShortcut.of("Ctrl+,") == shortcut(.character(","), [.control]))
        #expect(CommandShortcut.of("Ctrl+Shift+É") == shortcut(.character("é"), [.control, .shift]))
    }

    @Test func leavesOutWhatAHardwareKeyboardHasNoShortcutFor() {
        for text in [
            "", "E", "Shift+E", "Alt+E", "Ctrl+", "+", "Ctrl+F5", "Num+Ctrl+1", "Ctrl+K, Ctrl+C", "Super+E",
            "Ctrl+Bogus", "Ctrl + E", "Ctrl+ ",
        ] {
            #expect(CommandShortcut.of(text) == nil, "\(text)")
        }
    }

    @Test func whatTheAppAndTheSystemHoldIsLeftToThem() {
        // Command is the app's and the system's: copy, paste, undo, reconnect, find; Ctrl+R is the history, Ctrl+Tab
        // the next game
        for text in ["Meta+R", "Meta+C", "Meta+Shift+Z", "Ctrl+Meta+F", "Ctrl+R", "Ctrl+Tab", "Ctrl+Shift+Tab"] {
            #expect(CommandShortcut.of(text)?.takenByTheApp == true, "\(text)")
        }
        for text in ["Ctrl+E", "Ctrl+Shift+M", "Alt+Ctrl+1", "Ctrl+Up"] {
            #expect(CommandShortcut.of(text)?.takenByTheApp == false, "\(text)")
        }
    }
}
