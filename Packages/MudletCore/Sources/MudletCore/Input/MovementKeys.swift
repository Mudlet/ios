import Foundation

/// A key of the movement pad. command is its way's short English word, the key of Mudlet's generic mapper's
/// `lang_dirs` whose word it sends (MapperDirections); numpad the number pad's digit desktop players walk that way
/// with, nil for the four ways the number pad has no key for.
public enum MovementKey: CaseIterable, Sendable, Hashable {
    case north, northeast, east, southeast, south, southwest, west, northwest, up, down, `in`, out

    public var command: String {
        switch self {
        case .north: "n"
        case .northeast: "ne"
        case .east: "e"
        case .southeast: "se"
        case .south: "s"
        case .southwest: "sw"
        case .west: "w"
        case .northwest: "nw"
        case .up: "u"
        case .down: "d"
        case .in: "in"
        case .out: "out"
        }
    }

    public var numpad: Character? {
        switch self {
        case .north: "8"
        case .northeast: "9"
        case .east: "6"
        case .southeast: "3"
        case .south: "2"
        case .southwest: "1"
        case .west: "4"
        case .northwest: "7"
        case .up, .down, .in, .out: nil
        }
    }

    /// Whether it is one of the four ways between north, east, south and west, which a game may have no exits for
    public var diagonal: Bool { [.northeast, .southeast, .southwest, .northwest].contains(self) }

    /// What a tap does in a profile with these key bindings: the binding on this way's number pad key runs where the
    /// profile has one, as that key does for a desktop player, so that the profile's own walking is used; else
    /// command's word is sent.
    public func press(_ bindings: Set<KeyBinding>) -> MovementPress {
        guard let digit = numpad, let code = digit.unicodeScalars.first?.value else { return .command(command) }
        // The digit with Num Lock on, as desktop records a binding made on that key
        let key = KeyBinding(key: Int(code), modifiers: KeyModifier.keypad.bit)
        return bindings.contains(key) ? .binding(key, text: String(digit)) : .command(command)
    }

    /// The key for a room's exit direction as RoomExitInfo names it; nil for a special exit
    public static func ofExit(_ direction: String) -> MovementKey? {
        allCases.first { $0.exit == direction }
    }

    // A special exit's command can be "u" or "d"
    private var exit: String {
        switch self {
        case .up: "up"
        case .down: "down"
        default: command
        }
    }
}

/// What a tap on a MovementKey does
public enum MovementPress: Sendable, Hashable {
    /// Sends the word for the way the line names, as if typed
    case command(String)
    /// Presses the key binding on key, which types text on a keyboard
    case binding(KeyBinding, text: String)
}

extension MovementKey {
    /// Walks this way in the engine's profile, whose key bindings are bindings: presses the binding press gives, or
    /// sends the mapper's word for the way (MapperDirections), read now, as if typed, with send. A binding the profile
    /// no longer has, as bindings is the last IFrontend.keyBindings and a script may have changed them since, sends
    /// the word.
    @MainActor
    public func walk(_ engine: any IEngine, bindings: Set<KeyBinding>, send: (String) -> Void) throws(EngineRefusal) {
        // keyKept is not one: for a key the bindings list, the engine gives it only while the game hides input, when
        // the word would go as the password
        if case let .binding(key, text) = press(bindings),
            try engine.pressKey(key.key, modifiers: key.modifiers, text: text) != .noBinding
        {
            return
        }
        send(MapperDirections.word(command, engine: engine))
    }

    /// walk, sending with the engine's send
    @MainActor
    public func walk(_ engine: any IEngine, bindings: Set<KeyBinding>) throws(EngineRefusal) {
        try walk(engine, bindings: bindings) { engine.send($0) }
    }
}

/// Where the movement pad's keys are, and when it shows
public enum MovementPadLayout {
    /// The rows from the top, each from west to east as on a map and the number pad; nil is a gap
    public static let rows: [[MovementKey?]] = [
        [.in, .northwest, .north, .northeast, .up],
        [nil, .west, nil, .east, nil],
        [.out, .southwest, .south, .southeast, .down],
    ]

    /// A key's side in points, a touch target's least
    public static let keySide = 48

    /// The narrowest window the pad shows in, a small phone's: its keys, the button that hides it and the row's
    /// padding take 304
    public static let minWidth = 320

    /// The lowest window the pad shows in: one lower, a phone on its side for one, would keep too little of the game's
    /// text
    public static let minHeight = 480

    /// Whether the pad shows in a window of width by height points: only with its setting on (enabled), and not while
    /// the game hides input, when a tap would send a direction as the password; with a hardware keyboard, which walks
    /// better; with the on-screen keyboard up, which leaves the game's text too little room for both; or in a window
    /// too small for it.
    public static func shown(enabled: Bool, hiddenInput: Bool, hardwareKeyboard: Bool, keyboardUp: Bool, width: Int, height: Int) -> Bool {
        enabled && !hiddenInput && !hardwareKeyboard && !keyboardUp && width >= minWidth && height >= minHeight
    }

    /// The middle of rows, a gap in the current design, where the Thumb pad has the key that walks the last way again
    public static let middleRow = 1
    public static let middleColumn = 2

    /// The Swipe pad's list of the ways, those a swipe cannot give first
    public static let listed: [MovementKey] = [.up, .down, .in, .out, .north, .northeast, .east, .southeast, .south, .southwest, .west, .northwest]

    /// listed, less the diagonals unless diagonals
    public static func listed(diagonals: Bool) -> [MovementKey] { diagonals ? listed : listedStraight }

    private static let listedStraight = listed.filter { !$0.diagonal }

    // A swipe's way by its angle, anticlockwise from east, each an eighth of the turn about it
    private static let swipeWays: [MovementKey] = [.east, .northeast, .north, .northwest, .west, .southwest, .south, .southeast]
    private static let straightWays = swipeWays.filter { !$0.diagonal }

    /// The way a swipe of dx right and dy down goes, as on a map with north up; nil for one shorter than least, a tap.
    /// Each compass way takes the eighth of the turn about it, or, without diagonals, north, east, south and west each
    /// take the quarter of the turn about it, so that a swipe at any angle walks.
    public static func swipe(dx: Double, dy: Double, least: Double, diagonals: Bool) -> MovementKey? {
        if (dx * dx + dy * dy).squareRoot() < least { return nil }
        let ways = diagonals ? swipeWays : straightWays
        let parts = Int((atan2(-dy, dx) / (2 * Double.pi / Double(ways.count))).rounded())
        return ways[(parts % ways.count + ways.count) % ways.count]
    }
}
