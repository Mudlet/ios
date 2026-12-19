/// A key the profile binds, as a key command names it (UIKit's `UIKeyCommand`), so that the game screen takes the key
/// before the input line types it, as Android's game screen and desktop's command line send a bound key to the
/// binding first. A key command matches the character a key types, with Shift's, and the modifier flags; it is the way
/// back from `HardwareKeys.of`.
public struct BoundKeyCommand: Sendable, Hashable {
    public enum Input: Sendable, Hashable {
        /// The key that types this: a letter in lower case, which Shift held makes upper, another character as it is
        /// typed with Shift where the binding holds Shift; Tab, Return, Backspace and Space by their characters
        case character(String)
        case escape, upArrow, downArrow, leftArrow, rightArrow, home, end, pageUp, pageDown, deleteForward
        /// F1 to F12
        case function(Int)
    }

    public let binding: KeyBinding
    public let input: Input
    public let held: HardwareKeys.Held
    /// A key of the number pad
    public let keypad: Bool
    /// What the key types, for `pressKey`: the character of a printable key held with nothing but Shift, as
    /// `HardwareKeys.typesFromCaret` has it, else nothing
    public let text: String

    private static let backtab = 0x0100_0002
    private static let functionKeys = 12

    private static let named: [Int: Input] = [
        QtKeys.escape: .escape, QtKeys.tab: .character("\t"), backtab: .character("\t"),
        QtKeys.backspace: .character("\u{8}"), QtKeys.return: .character("\r"), QtKeys.up: .upArrow,
        QtKeys.down: .downArrow, QtKeys.left: .leftArrow, QtKeys.right: .rightArrow, QtKeys.home: .home,
        QtKeys.end: .end, QtKeys.pageUp: .pageUp, QtKeys.pageDown: .pageDown, QtKeys.delete: .deleteForward,
    ]

    /// The key command for `binding`; nil for a key no key command names (Insert, Pause, Print, F13 and up), or a
    /// number pad key with Num Lock off, which iOS never reports
    public static func of(_ binding: KeyBinding) -> BoundKeyCommand? {
        let bits = binding.modifiers
        var held: HardwareKeys.Held = []
        if bits & KeyModifier.shift.bit != 0 { held.insert(.shift) }
        if bits & KeyModifier.control.bit != 0 { held.insert(.control) }
        if bits & KeyModifier.alt.bit != 0 { held.insert(.alt) }
        if bits & KeyModifier.meta.bit != 0 { held.insert(.command) }
        let keypad = bits & KeyModifier.keypad.bit != 0
        let key = binding.key
        let input: Input
        var typed = ""
        switch key {
        case QtKeys.enter where keypad:
            input = .character("\r")
        case _ where named[key] != nil:
            guard !keypad, let name = named[key] else { return nil }
            input = name
        case QtKeys.f1..<QtKeys.f1 + functionKeys:
            input = .function(key - QtKeys.f1 + 1)
        case QtKeys.space:
            input = .character(" ")
            typed = " "
        case 0x21..<0x0100_0000:
            guard let scalar = Unicode.Scalar(UInt32(key)), !(0x7F...0x9F).contains(key) else { return nil }
            let lower = lowerCased(scalar)
            if keypad || lower == scalar {
                input = .character(String(scalar))
                typed = String(scalar)
            } else {
                input = .character(String(lower))
                typed = String(held.contains(.shift) ? scalar : lower)
            }
        default:
            return nil
        }
        let text = held.isDisjoint(with: [.control, .alt, .command]) ? typed : ""
        return BoundKeyCommand(binding: binding, input: input, held: held, keypad: keypad, text: text)
    }

    /// The key commands for the profile's `bindings`, in a stable order, leaving out a key the game screen's main window
    /// shortcuts take (`GameShortcuts.desktop`), as a QShortcut beats a binding on the desktop
    public static func all(_ bindings: Set<KeyBinding>) -> [BoundKeyCommand] {
        bindings.compactMap(of).filter { !$0.takenByShortcut }
            .sorted { ($0.binding.key, $0.binding.modifiers) < ($1.binding.key, $1.binding.modifiers) }
    }

    private var takenByShortcut: Bool {
        guard case .character(let typed) = input, typed.unicodeScalars.count == 1,
            let scalar = typed.unicodeScalars.first, ("a"..."z").contains(scalar)
        else { return false }
        let usage = HardwareKeys.Usage.a + Int(scalar.value - 0x61)
        return GameShortcuts.desktop(usage: usage, held: held) != nil
    }

    // The one-character lower case, else the character as it is, the way back from HardwareKeys' upper case
    private static func lowerCased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        let lower = scalar.properties.lowercaseMapping.unicodeScalars
        return lower.count == 1 ? lower.first ?? scalar : scalar
    }
}

extension GameShortcuts {
    /// The key binding on the key of `action`'s shortcut, a letter as a US keyboard has it, as `HardwareKeys.of` names
    /// the key; nil for an action whose key is not a letter
    public static func binding(_ action: GameShortcut) -> KeyBinding? {
        typealias Usage = HardwareKeys.Usage
        guard let shortcut = list(caretKey: .none).first(where: { $0.action == action }),
            (Usage.a..<Usage.a + 26).contains(shortcut.usage),
            let letter = Unicode.Scalar(UInt32(0x61 + shortcut.usage - Usage.a))
        else { return nil }
        return HardwareKeys.of(usage: shortcut.usage, held: shortcut.held, shifted: String(letter))
    }
}
