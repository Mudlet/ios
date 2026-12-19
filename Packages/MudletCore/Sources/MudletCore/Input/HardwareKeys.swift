/// A hardware key as Qt's key event gives it on the desktop, which is how Mudlet's key bindings name keys: Qt's key
/// code and modifier bits, from the HID usage and modifier flags UIKit's `UIKey` gives (Android's `ui/game/HardwareKeys`,
/// from its key codes).
public enum HardwareKeys {
    /// The keys held with a key, as `UIKeyModifierFlags` has them
    public struct Held: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let shift = Held(rawValue: 1 << 0)
        public static let control = Held(rawValue: 1 << 1)
        /// Option
        public static let alt = Held(rawValue: 1 << 2)
        public static let command = Held(rawValue: 1 << 3)
    }

    /// The HID usages of the keyboard page (`UIKeyboardHIDUsage`) that are not named by the character they type
    public enum Usage {
        public static let a = 0x04
        public static let one = 0x1E
        public static let returnKey = 0x28
        public static let escape = 0x29
        public static let backspace = 0x2A
        public static let tab = 0x2B
        public static let space = 0x2C
        public static let f1 = 0x3A
        public static let f12 = 0x45
        public static let printScreen = 0x46
        public static let scrollLock = 0x47
        public static let pause = 0x48
        public static let insert = 0x49
        public static let home = 0x4A
        public static let pageUp = 0x4B
        public static let deleteForward = 0x4C
        public static let end = 0x4D
        public static let pageDown = 0x4E
        public static let rightArrow = 0x4F
        public static let leftArrow = 0x50
        public static let downArrow = 0x51
        public static let upArrow = 0x52
        public static let keypadSlash = 0x54
        public static let keypadAsterisk = 0x55
        public static let keypadHyphen = 0x56
        public static let keypadPlus = 0x57
        public static let keypadEnter = 0x58
        public static let keypad1 = 0x59
        public static let keypad5 = 0x5D
        public static let keypad8 = 0x60
        public static let keypad0 = 0x62
        public static let keypadPeriod = 0x63
        public static let application = 0x65
        public static let keypadEqualSign = 0x67
        public static let f13 = 0x68
        public static let f24 = 0x73
        public static let help = 0x75
        public static let menu = 0x76
        public static let keypadComma = 0x85
        public static let keypadOpenParenthesis = 0xB6
        public static let keypadCloseParenthesis = 0xB7
        public static let leftControl = 0xE0
        public static let leftShift = 0xE1
        public static let rightGUI = 0xE7
    }

    private static let backtab = 0x0100_0002
    private static let print = 0x0100_0009
    private static let clear = 0x0100_000b
    private static let scrollLock = 0x0100_0026
    private static let menu = 0x0100_0055
    private static let help = 0x0100_0058

    private static let named: [Int: Int] = [
        Usage.escape: QtKeys.escape, Usage.backspace: QtKeys.backspace, Usage.returnKey: QtKeys.return,
        Usage.insert: QtKeys.insert, Usage.deleteForward: QtKeys.delete, Usage.pause: QtKeys.pause,
        Usage.printScreen: print, Usage.home: QtKeys.home, Usage.end: QtKeys.end, Usage.leftArrow: QtKeys.left,
        Usage.upArrow: QtKeys.up, Usage.rightArrow: QtKeys.right, Usage.downArrow: QtKeys.down,
        Usage.pageUp: QtKeys.pageUp, Usage.pageDown: QtKeys.pageDown, Usage.space: QtKeys.space,
        Usage.scrollLock: scrollLock, Usage.help: help, Usage.application: menu, Usage.menu: menu,
    ]

    // With Num Lock off a keypad digit is the key printed under it, as on the desktop: 0 to 9
    private static let keypadWithoutNumLock = [
        QtKeys.insert, QtKeys.end, QtKeys.down, QtKeys.pageDown, QtKeys.left, clear, QtKeys.right, QtKeys.home, QtKeys.up,
        QtKeys.pageUp,
    ]

    private static let keypadSigns: [Int: Int] = [
        Usage.keypadSlash: 0x2F, Usage.keypadAsterisk: 0x2A, Usage.keypadHyphen: 0x2D, Usage.keypadPlus: 0x2B,
        Usage.keypadEqualSign: 0x3D, Usage.keypadOpenParenthesis: 0x28,
        Usage.keypadCloseParenthesis: 0x29, Usage.keypadEnter: QtKeys.enter,
    ]

    private static let f6 = QtKeys.f1 + 5
    private static let anyModifier = KeyModifier.allCases.reduce(0) { $0 | $1.bit }

    /// The key of HID usage `usage` held with `held`; `shifted` is what it types with Shift alone, if held, as
    /// `UIKey.charactersIgnoringModifiers` gives it, since Qt names a printable key by the character it types
    /// upper-cased, Shift+1 as `!`. iOS reports no Num Lock, and a keypad types its digits, so `numLock` is on unless
    /// told. Nil for a key Qt names otherwise here, or a modifier alone. Control is Qt's Control and Command its Meta,
    /// as the keys say on another platform's keyboard.
    public static func of(usage: Int, held: Held, shifted: String, numLock: Bool = true) -> KeyBinding? {
        var modifiers = 0
        if held.contains(.shift) { modifiers |= KeyModifier.shift.bit }
        if held.contains(.control) { modifiers |= KeyModifier.control.bit }
        if held.contains(.alt) { modifiers |= KeyModifier.alt.bit }
        if held.contains(.command) { modifiers |= KeyModifier.meta.bit }
        let keypad = modifiers | KeyModifier.keypad.bit
        switch usage {
        case Usage.keypad1...Usage.keypad0:
            // The keypad's usages run 1 to 9, then 0
            let digit = usage == Usage.keypad0 ? 0 : usage - Usage.keypad1 + 1
            return KeyBinding(key: numLock ? 0x30 + digit : keypadWithoutNumLock[digit], modifiers: keypad)
        // Qt names them by what they type: a comma and a point change places on some layouts, as Brazil's
        case Usage.keypadPeriod:
            let typed = printable(shifted).map { Int($0.value) } ?? 0x2E
            return KeyBinding(key: numLock ? typed : QtKeys.delete, modifiers: keypad)
        case Usage.keypadComma:
            return KeyBinding(key: printable(shifted).map { Int($0.value) } ?? 0x2C, modifiers: keypad)
        case let sign where keypadSigns[sign] != nil:
            return KeyBinding(key: keypadSigns[sign]!, modifiers: keypad)
        case Usage.f1...Usage.f12:
            return KeyBinding(key: QtKeys.f1 + usage - Usage.f1, modifiers: modifiers)
        case Usage.f13...Usage.f24:
            return KeyBinding(key: QtKeys.f1 + 12 + usage - Usage.f13, modifiers: modifiers)
        // Qt gives Shift+Tab its own key
        case Usage.tab:
            return KeyBinding(key: held.contains(.shift) ? backtab : QtKeys.tab, modifiers: modifiers)
        case let name where named[name] != nil:
            return KeyBinding(key: named[name]!, modifiers: modifiers)
        case Usage.leftControl...Usage.rightGUI:
            return nil
        default:
            guard let typed = printable(shifted) else { return nil }
            return KeyBinding(key: Int(upperCased(typed).value), modifiers: modifiers)
        }
    }

    /// Whether `key` is the one `caretKey` names, as desktop's `Host::caretShortcutMatches` has it
    public static func caretKeyMatches(_ caretKey: CaretKey, _ key: KeyBinding?) -> Bool {
        guard let key else { return false }
        switch caretKey {
        case .none: return false
        case .tab: return key.key == QtKeys.tab && key.modifiers & KeyModifier.control.bit == 0
        case .ctrlTab: return key.key == QtKeys.tab && key.modifiers & KeyModifier.control.bit != 0
        case .f6: return key.key == f6 && key.modifiers & anyModifier == 0
        }
    }

    /// A key that moves the console's caret
    public enum CaretStep: Sendable {
        case up, down, pageUp, pageDown, home, end
    }

    /// The line the console's caret moves to with `step` from `from`, one of the lines 0 to `last`: a line for Up or
    /// Down, `page` lines for Page Up and Page Down, and the first or the last for Control with Home or End, as on
    /// Android, or Command with Up or Down, as on a Mac. Nil for Home or End alone, which do not move it. The app drops
    /// deleted lines, so none is passed over; `caretStop` skips them, as Android's console must.
    public static func caretTarget(_ step: CaretStep, held: Held, from: Int, page: Int, last: Int) -> Int? {
        let to: Int? =
            switch step {
            case .up: held.contains(.command) ? 0 : from - 1
            case .down: held.contains(.command) ? last : from + 1
            case .pageUp: from - max(page, 1)
            case .pageDown: from + max(page, 1)
            case .home: held.contains(.control) ? 0 : nil
            case .end: held.contains(.control) ? last : nil
            }
        return to.map { min(max($0, 0), max(last, 0)) }
    }

    /// The line the console's caret goes to from `from` towards `to`, of the lines 0 to `last`, passing over those
    /// `hidden` says are not drawn, which no focus reaches: the first drawn one at or past `to`, else the nearest drawn
    /// one between, else `from`
    public static func caretStop(from: Int, to: Int, last: Int, hidden: (Int) -> Bool) -> Int {
        guard last >= 0 else { return from }
        let target = min(max(to, 0), last)
        let step = target > from ? 1 : -1
        var i = target
        while (0...last).contains(i) {
            if !hidden(i) { return i }
            i += step
        }
        i = target - step
        while i != from && (0...last).contains(i) {
            if !hidden(i) { return i }
            i -= step
        }
        return from
    }

    /// Whether a key held with `held` that types `typed` goes from the console's caret to the input line, as desktop's
    /// `TTextEdit::keyPressEvent` sends it: a printable character, with no Control, Option or Command
    public static func typesFromCaret(_ held: Held, _ typed: String) -> Bool {
        held.isDisjoint(with: [.control, .alt, .command]) && printable(typed) != nil
    }

    /// Whether a key held with `held` that types `typed` opens the menu of the console caret's line: Return or the
    /// keypad's Enter, as Android's Enter or a remote's centre, but not with Command, which iPadOS's shortcuts take
    public static func opensCaretLineMenu(_ held: Held, _ typed: String) -> Bool {
        !held.contains(.command) && (typed == "\r" || typed == "\u{3}")
    }

    // The one character a key types, if it is not a control character, as Java's Character.isISOControl, nor one of
    // AppKit's function-key characters (NSUpArrowFunctionKey and on), which a Mac gives for a key that types nothing;
    // U+F8FF past them is the Apple logo, which Option types
    private static func printable(_ typed: String) -> Unicode.Scalar? {
        guard typed.unicodeScalars.count == 1, let scalar = typed.unicodeScalars.first else { return nil }
        let v = scalar.value
        return v <= 0x1F || (0x7F...0x9F).contains(v) || (0xF700...0xF7FF).contains(v) ? nil : scalar
    }

    // Java's Character.toUpperCase: the one-character upper case, else the character as it is
    private static func upperCased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        let upper = scalar.properties.uppercaseMapping.unicodeScalars
        return upper.count == 1 ? upper.first! : scalar
    }
}
