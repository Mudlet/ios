import MudletCore
import SwiftUI

extension KeyboardShortcut {
    /// The game screen's key for `action`, as `GameShortcuts` lists it: desktop Mudlet's on macOS. The system's list
    /// of shortcuts, while Command is held on an iPad, names it by the title of the button it is on. Nil for a key that
    /// is not a letter.
    static func game(_ action: GameShortcut) -> KeyboardShortcut? {
        guard let shortcut = GameShortcuts.list(caretKey: .none).first(where: { $0.action == action }),
            let key = key(shortcut.usage)
        else { return nil }
        var modifiers: EventModifiers = []
        if shortcut.held.contains(.shift) { modifiers.insert(.shift) }
        if shortcut.held.contains(.control) { modifiers.insert(.control) }
        if shortcut.held.contains(.alt) { modifiers.insert(.option) }
        if shortcut.held.contains(.command) { modifiers.insert(.command) }
        return KeyboardShortcut(key, modifiers: modifiers)
    }

    private static func key(_ usage: Int) -> KeyEquivalent? {
        typealias Usage = HardwareKeys.Usage
        guard (Usage.a..<Usage.a + 26).contains(usage) else { return nil }
        return Unicode.Scalar(UInt32(0x61 + usage - Usage.a)).map { KeyEquivalent(Character($0)) }
    }
}

extension HardwareKeys.Held {
    /// The modifiers SwiftUI reports a key pressed with, as MudletCore names them
    init(_ modifiers: EventModifiers) {
        self = []
        if modifiers.contains(.shift) { insert(.shift) }
        if modifiers.contains(.control) { insert(.control) }
        if modifiers.contains(.option) { insert(.alt) }
        if modifiers.contains(.command) { insert(.command) }
    }
}
