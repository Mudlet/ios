/// The keyboard shortcut of a command a package added, from AddonCommandInfo.shortcut, as a hardware keyboard presses
/// it: the text addCommand() took, which the engine reads as Qt's `QKeySequence` does, "Ctrl+Shift+E" or "Meta+F2".
/// Qt's Control is the Control key and its Meta the Command key, as HardwareKeys sends a key the engine compares with
/// the same sequence.
public struct CommandShortcut: Sendable, Hashable {
    /// A key a SwiftUI shortcut can name
    public enum Key: Sendable, Hashable {
        /// The character the key types with no modifier, a letter in lower case
        case character(Character)
        case upArrow, downArrow, leftArrow, rightArrow, escape, delete, deleteForward, home, end, pageUp, pageDown
        case tab, space, returnKey
    }

    public let key: Key
    public let held: HardwareKeys.Held

    public init(key: Key, held: HardwareKeys.Held) {
        self.key = key
        self.held = held
    }

    /// The shortcut `text` names, as Qt's `QKeySequence` reads its portable form, in any letter case: modifiers each
    /// ending in '+', then one key, by the character it types or Qt's name for it. Nil for one a hardware keyboard has
    /// no SwiftUI shortcut for: a sequence of more than one key, a function key or a keypad key, and any held with
    /// neither Control nor Command, which Mudlet's input line keeps for typing and editing, as the app's does.
    public static func of(_ text: String) -> CommandShortcut? {
        var rest = Substring(text.lowercased())
        while rest.first?.isWhitespace == true { rest.removeFirst() }
        while rest.last?.isWhitespace == true { rest.removeLast() }
        var held: HardwareKeys.Held = []
        // Every part before the last '+' is a modifier, the last '+' itself the key where the text ends "++"
        while let plus = rest.dropFirst().firstIndex(of: "+") {
            guard let modifier = modifiers[String(rest[..<plus])] else { return nil }
            held.insert(modifier)
            rest = rest[rest.index(after: plus)...]
        }
        guard !held.isDisjoint(with: [.control, .command]), let key = key(String(rest)) else { return nil }
        return CommandShortcut(key: key, held: held)
    }

    private static let modifiers: [String: HardwareKeys.Held] = [
        "ctrl": .control, "shift": .shift, "alt": .alt, "meta": .command,
    ]

    // Qt's names of the keys, lower-cased, as `QKeySequence` matches them; Enter is the keypad's Return
    private static let named: [String: Key] = [
        "up": .upArrow, "down": .downArrow, "left": .leftArrow, "right": .rightArrow, "esc": .escape,
        "backspace": .delete, "del": .deleteForward, "home": .home, "end": .end, "pgup": .pageUp, "pgdown": .pageDown,
        "tab": .tab, "space": .space, "return": .returnKey, "enter": .returnKey,
    ]

    private static func key(_ name: String) -> Key? {
        if name.count == 1, let character = name.first, !character.isWhitespace {
            return .character(character)
        }
        return named[name]
    }

    /// Whether the app or the system holds this key, which a package's command then does not take: Command with any
    /// key is theirs (copy, paste, undo, the game's Cmd+R, Cmd+D, the map's Cmd+F), and Ctrl+Tab goes to the next game.
    /// Two of SwiftUI's shortcuts on one key leave which runs to chance
    public var takenByTheApp: Bool { held.contains(.command) || (held.contains(.control) && key == .tab) }
}
