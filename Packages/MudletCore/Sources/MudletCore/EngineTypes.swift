import Foundation

// The values IEngine, IEngineControl and IEngineHost take and give, as native/api's IEngine.h, Link.h and Profile.h
// have them. Swift protocols cannot nest types, so those IEngine.h nests (IEngine::Proxy, IEngine::RoomEdit and the
// rest) are top-level here under the same names, and its constants are EngineLimits'.

/// IEngine's static constants
public enum EngineLimits {
    /// IEngine.setMapScale's most
    public static let maxMapScale = 8.0
    /// IEngine.setAppMapSize's most
    public static let maxAppMapScale = 4.0
    /// IEngine.errorConsole(): the last maxErrorConsoleEntries entries, fewer if their text passes
    /// maxErrorConsoleChars; a text longer than maxErrorConsoleText is cut, with an ellipsis after it
    public static let maxErrorConsoleEntries = 1000
    public static let maxErrorConsoleChars = 1_000_000
    public static let maxErrorConsoleText = 10000
}

/// What a link of a console offers now, as THeadlessSession::Link has it: native/api's Link, renamed as SwiftUI has a
/// Link of its own
public struct ConsoleLink: Sendable, Hashable {
    /// An item of its menu; a separator has no label
    public struct Item: Sendable, Hashable {
        public var label: String
        public var enabled: Bool
        public var separator: Bool

        public init(label: String = "", enabled: Bool = true, separator: Bool = false) {
            self.label = label
            self.enabled = enabled
            self.separator = separator
        }
    }

    public var tooltip: String
    public var menu: Bool
    public var menuTitle: String
    public var items: [Item]
    public var spoiler: Bool
    public var revealed: Bool
    public var disabled: Bool
    public var concealed: Bool
    public var visited: Bool
    public var selected: Bool
    /// How the link is painted now, in ColorRun's colours and attribute bits; none where the run's own applies
    public var fg: Int?
    public var bg: Int?
    public var styles: TextAttributes?

    public init(tooltip: String = "", menu: Bool = false, menuTitle: String = "", items: [Item] = [], spoiler: Bool = false, revealed: Bool = false, disabled: Bool = false, concealed: Bool = false, visited: Bool = false, selected: Bool = false, fg: Int? = nil, bg: Int? = nil, styles: TextAttributes? = nil) {
        self.tooltip = tooltip
        self.menu = menu
        self.menuTitle = menuTitle
        self.items = items
        self.spoiler = spoiler
        self.revealed = revealed
        self.disabled = disabled
        self.concealed = concealed
        self.visited = visited
        self.selected = selected
        self.fg = fg
        self.bg = bg
        self.styles = styles
    }
}

/// What openProfile gives a profile for this run only, each empty for none: the game's password and its proxy's.
/// Neither is stored or logged.
public struct ProfilePasswords: Sendable, Hashable {
    public var game: String
    public var proxy: String

    public init(game: String = "", proxy: String = "") {
        self.game = game
        self.proxy = proxy
    }
}

/// A profile as the UI sees it: a name and the game it connects to. The password is never part of it.
public struct Profile: Sendable, Hashable {
    public var name: String
    public var host: String
    public var port: Int
    public var tls: Bool
    public var login: String
    public var autoReconnect: Bool

    public init(name: String = "", host: String = "", port: Int = 23, tls: Bool = false, login: String = "", autoReconnect: Bool = false) {
        self.name = name
        self.host = host
        self.port = port
        self.tls = tls
        self.login = login
        self.autoReconnect = autoReconnect
    }

    /// Why name cannot be a new profile's name, empty if it can: Mudlet's rules for a profile folder (MudletApp's),
    /// refused rather than corrected so the UI shows the name the engine will use
    public static func newNameProblem(_ name: String) -> String {
        // QString::trimmed() takes off what QChar::isSpace() calls space, which Unicode's White_Space is
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "a profile needs a name"
        }
        if name != trimmed {
            return "a profile name cannot start or end with a space"
        }
        let allowed = Set(". _()0123456789-#&".unicodeScalars)
        for c in name.unicodeScalars {
            let letter = ("a"..."z").contains(c) || ("A"..."Z").contains(c)
            if !letter && !allowed.contains(c) {
                return "a profile name can have only the letters A to Z, digits, spaces and . _ ( ) - # &"
            }
        }
        if name == "." || name.contains("..") {
            return "a profile name cannot be \".\" or have \"..\" in it"
        }
        return ""
    }
}

/// The UI's pointer on a script window, as THeadlessSession::WindowPointerEvent describes it
public struct PointerEvent: Sendable, Hashable {
    /// As upstream names them on the wire. PointerEvent::Type in C++, where Swift reserves Type.
    public enum Kind: Sendable, Hashable { case press, release, doubleClick, move, enter, leave, wheel }
    /// Qt::LeftButton and Qt::RightButton
    public static let leftButton = 1
    public static let rightButton = 2
    public var kind: Kind
    /// In the window's pixels, from its top left corner
    public var position: Point
    /// Qt's values: the button that changed, for a press, release or double-click, and those held after it
    public var button: Int
    public var buttons: Int
    /// Qt::KeyboardModifiers
    public var modifiers: Int
    /// The wheel's turn in eighths of a degree, as QWheelEvent::angleDelta().y()
    public var wheelY: Int

    public init(kind: Kind = .move, position: Point = .zero, button: Int = 0, buttons: Int = 0, modifiers: Int = 0, wheelY: Int = 0) {
        self.kind = kind
        self.position = position
        self.button = button
        self.buttons = buttons
        self.modifiers = modifiers
        self.wheelY = wheelY
    }
}

/// An image as PNG, and its size in pixels
public struct PngImage: Sendable, Hashable {
    /// The largest side IEngine.image scales to or reads, so that a huge file is not decoded whole for a UI that could
    /// not take it in one frame
    public static let maxSide = 4096
    public var png: Data
    public var size: Size

    public init(png: Data = Data(), size: Size = .zero) {
        self.png = png
        self.size = size
    }
}

/// What the UI knows of where it draws the main window, which scripts read with getMainWindowInfo() (libmudlet's
/// TMainWindowInfo::Device): whether the pointer is a finger and can hover, the screen's density, and Mudlet's pixels
/// per point as the UI scales the main window
public struct MainWindowDevice: Sendable, Hashable {
    public var coarsePointer: Bool
    public var hover: Bool
    public var devicePixelRatio: Double
    public var pixelScale: Double

    public init(coarsePointer: Bool = false, hover: Bool = true, devicePixelRatio: Double = 1, pixelScale: Double = 1) {
        self.coarsePointer = coarsePointer
        self.hover = hover
        self.devicePixelRatio = devicePixelRatio
        self.pixelScale = pixelScale
    }
}

/// IEngine::KeyPress, renamed as SwiftUI has a KeyPress of its own. A key pressed on the UI's input line: a binding of
/// it ran, a command whose shortcut it is ran, no binding took it, or Mudlet's line keeps it for itself, for the UI to
/// handle
public enum KeyPressResult: Sendable, Hashable { case bindingRan, commandRan, noBinding, keyKept }

/// Which map showRoom, moveMap and followPlayer act on: the mapper window's (IFrontend.map) or the app's own
/// (IFrontend.appMap)
public enum MapTarget: Sendable, Hashable { case mapper, app }

/// What IEngine.editRoom sets of a room: each left nil is kept; position is x, y (north up) and z
public struct RoomEdit: Sendable, Hashable {
    public var name: String?
    public var symbol: String?
    public var env: Int?
    public var weight: Int?
    public var locked: Bool?
    public var position: Position?

    /// std::array<int, 3> in C++
    public struct Position: Sendable, Hashable {
        public var x: Int
        public var y: Int
        public var z: Int

        public init(x: Int, y: Int, z: Int) {
            self.x = x
            self.y = y
            self.z = z
        }
    }

    public init(name: String? = nil, symbol: String? = nil, env: Int? = nil, weight: Int? = nil, locked: Bool? = nil, position: Position? = nil) {
        self.name = name
        self.symbol = symbol
        self.env = env
        self.weight = weight
        self.locked = locked
        self.position = position
    }
}

/// The profile's SOCKS5 proxy, as the Connection tab of Mudlet's preferences holds it, but for its password, which
/// only openProfile gives
public struct Proxy: Sendable, Hashable {
    public var use: Bool
    public var host: String
    /// 0 for none
    public var port: Int
    public var user: String

    public init(use: Bool = false, host: String = "", port: Int = 0, user: String = "") {
        self.use = use
        self.host = host
        self.port = port
        self.user = user
    }
}

/// The profile's triggers, aliases, scripts, timers, keys and buttons, as the desktop's script editor reads and
/// changes them
public enum ScriptItemKind: Sendable, Hashable, CaseIterable { case trigger, alias, script, timer, key, button }

/// Where in an item searchScriptItems found its text (THeadlessSession::ScriptSearchField)
public enum ScriptSearchField: Sendable, Hashable { case name, command, commandDown, commandUp, pattern, event, css, lua }

public struct ScriptSearchMatch: Sendable, Hashable {
    public var kind: ScriptItemKind
    public var item: Int
    public var name: String
    public var field: ScriptSearchField
    /// Which pattern, event handler or line of the field, from 0
    public var index: Int
    /// That field or line, and where in it the match starts, from 0
    public var text: String
    public var start: Int

    public init(kind: ScriptItemKind = .trigger, item: Int = 0, name: String = "", field: ScriptSearchField = .name, index: Int = 0, text: String = "", start: Int = 0) {
        self.kind = kind
        self.item = item
        self.name = name
        self.field = field
        self.index = index
        self.text = text
        self.start = start
    }
}

public struct ScriptSearch: Sendable, Hashable {
    public var matches: [ScriptSearchMatch]
    /// There were more than the limit
    public var more: Bool

    public init(matches: [ScriptSearchMatch] = [], more: Bool = false) {
        self.matches = matches
        self.more = more
    }
}

/// The profile's Lua variables as the desktop editor's Variables view lists them (THeadlessSession::variables())
public enum VariableType: Sendable, Hashable { case other, boolean, number, string, table, function }

public struct VariableKey: Sendable, Hashable {
    public var name: String
    public var type: VariableType

    public init(name: String = "", type: VariableType = .string) {
        self.name = name
        self.type = type
    }
}

public struct Variable: Sendable, Hashable {
    public var key: VariableKey
    public var type: VariableType
    /// The whole of a string, number or boolean; empty for the rest
    public var value: String
    public var hidden: Bool
    /// A table's members, and whether every one has a number for its key
    public var members: Int
    public var membersIndexed: Bool

    public init(key: VariableKey = VariableKey(), type: VariableType = .other, value: String = "", hidden: Bool = false, members: Int = 0, membersIndexed: Bool = false) {
        self.key = key
        self.type = type
        self.value = value
        self.hidden = hidden
        self.members = members
        self.membersIndexed = membersIndexed
    }
}

public struct Variables: Sendable, Hashable {
    public var variables: [Variable]
    /// How many hidden ones were left out
    public var hiddenLeftOut: Int

    public init(variables: [Variable] = [], hiddenLeftOut: Int = 0) {
        self.variables = variables
        self.hiddenLeftOut = hiddenLeftOut
    }
}

/// What is wrong with Lua that does not compile (THeadlessSession::checkLua()): the line Lua names, from 1, or 0 where
/// it names none, and its message
public struct LuaProblem: Sendable, Hashable {
    public var line: Int
    public var message: String

    public init(line: Int = 0, message: String = "") {
        self.line = line
        self.message = message
    }

    /// The problem in an item's error, where that is Lua's: `Lua syntax error:[string "Script: Counter"]:5: ` and what
    /// Lua found, as Mudlet writes it in every language. Nil for an error of any other kind
    public init?(error: String) {
        // First, as a regex is slow to make, and a list has thousands of items with no error
        guard error.hasPrefix("Lua syntax error:"), let match = error.wholeMatch(of: #/Lua syntax error:\s*\[string ".*?"\]:(\d+):\s*(.*)/#.dotMatchesNewlines()),
            let line = Int(match.1)
        else { return nil }
        self.init(line: line, message: String(match.2))
    }
}

/// IEngineHost::ProfileState
public enum ProfileState: Sendable, Hashable { case starting, loaded, closing, restoring }
