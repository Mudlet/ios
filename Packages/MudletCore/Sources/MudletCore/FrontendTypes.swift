import Foundation

// The values IFrontend carries, as native/api/IFrontend.h has them. Each keeps its C++ name and fields; where Swift
// differs it says so here and in docs/architecture.md ("The contract").

/// ColorRun's attribute bits. An OptionSet over the same bits, where the C++ has an int and an enum.
public struct TextAttributes: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let bold = TextAttributes(rawValue: 1)
    public static let italic = TextAttributes(rawValue: 2)
    public static let underline = TextAttributes(rawValue: 4)
    public static let strikeOut = TextAttributes(rawValue: 8)
    public static let reverse = TextAttributes(rawValue: 16)
    public static let overline = TextAttributes(rawValue: 32)
    public static let blink = TextAttributes(rawValue: 64)
    public static let fastBlink = TextAttributes(rawValue: 128)
    public static let concealed = TextAttributes(rawValue: 256)
}

/// Part of a line in one colour and style. start and length count UTF-16 code units of the line's text, as QString
/// does.
public struct ColorRun: Sendable, Hashable {
    public var start: Int
    public var length: Int
    /// 0-15 for the ANSI palette, `rgbFlag | 0xRRGGBB` for an exact colour, -1 for the default
    public var fg: Int
    public var bg: Int
    public var attributes: TextAttributes
    /// The link the run is part of among the engine's links, 0 for none
    public var link: Int

    public static let rgbFlag = 0x1000000

    public init(start: Int = 0, length: Int = 0, fg: Int = -1, bg: Int = -1, attributes: TextAttributes = [], link: Int = 0) {
        self.start = start
        self.length = length
        self.fg = fg
        self.bg = bg
        self.attributes = attributes
        self.link = link
    }

    /// An exact colour as fg and bg hold it
    public static func rgb(_ rgb: Int) -> Int { rgbFlag | (rgb & 0xFFFFFF) }
}

/// A window a profile's scripts made, as THeadlessSession::ScriptWindow describes it, for the UI to draw
public struct ScriptWindowInfo: Sendable, Hashable {
    public var name: String
    /// Upstream's enum name: miniConsole, userWindow, label, commandLine, textBox, scrollBox, mapper or mxpFrame
    public var kind: String
    /// The window it is in, and that window's kind; both empty for the main window's area, a dock or an external frame
    public var parent: String
    public var parentKind: String
    /// In the parent's pixels; empty for a console's own command line
    public var geometry: Rect
    public var visible: Bool
    public var shown: Bool
    public var stackOrder: Int
    /// As ColorRun's, -1 for none; its alpha from 0 to 255, which a label's may have below 255
    public var background: Int
    public var backgroundAlpha: Int
    /// Empty and 0 for none
    public var fontFamily: String
    public var fontSize: Double
    public var inDock: Bool

    /// A user window's
    public struct Dock: Sendable, Hashable {
        public var autoDock: Bool
        /// left, right, top or bottom
        public var area: String
        public var floating: Bool
        public var title: String

        public init(autoDock: Bool = true, area: String = "", floating: Bool = false, title: String = "") {
            self.autoDock = autoDock
            self.area = area
            self.floating = floating
            self.title = title
        }
    }
    public var dock: Dock?

    /// A mini console's, user window's or MXP frame's
    public struct Console: Sendable, Hashable {
        /// The row it is scrolled back to, none while it follows new lines
        public var scrolledBackTo: Int?
        public var columns: Int
        public var rows: Int
        public var scrollBar: Bool
        public var timeStamps: Bool

        public init(scrolledBackTo: Int? = nil, columns: Int = 0, rows: Int = 0, scrollBar: Bool = false, timeStamps: Bool = false) {
            self.scrolledBackTo = scrolledBackTo
            self.columns = columns
            self.rows = rows
            self.scrollBar = scrollBar
            self.timeStamps = timeStamps
        }
    }
    public var console: Console?

    /// An MXP frame's tab header, drawn along its top above its console: each page by the name of the MXP frame it
    /// shows, the first being this frame's own console, with the title on its tab, and the index of the one in front.
    /// None for a frame without a header, a page among them, and the other kinds
    public struct FrameTabs: Sendable, Hashable {
        public var pages: [String]
        public var titles: [String]
        public var current: Int

        public init(pages: [String] = [], titles: [String] = [], current: Int = 0) {
            self.pages = pages
            self.titles = titles
            self.current = current
        }
    }
    public var frameTabs: FrameTabs?

    /// A command line's own Qt style sheet, as setCmdLineStyleSheet() gave it; empty for none and the other kinds
    public var styleSheet: String
    /// The packages whose code made it, sorted; empty for the profile's own, a mapper and an MXP frame. mobile is
    /// false only when none of them declares an interface that fits a phone, for the UI to leave it out
    public var packages: [String]
    public var mobile: Bool

    public init(
        name: String = "", kind: String = "", parent: String = "", parentKind: String = "", geometry: Rect = .zero,
        visible: Bool = false, shown: Bool = false, stackOrder: Int = 0, background: Int = -1,
        backgroundAlpha: Int = 255, fontFamily: String = "", fontSize: Double = 0, inDock: Bool = false,
        dock: Dock? = nil, console: Console? = nil, frameTabs: FrameTabs? = nil, styleSheet: String = "",
        packages: [String] = [], mobile: Bool = true
    ) {
        self.name = name
        self.kind = kind
        self.parent = parent
        self.parentKind = parentKind
        self.geometry = geometry
        self.visible = visible
        self.shown = shown
        self.stackOrder = stackOrder
        self.background = background
        self.backgroundAlpha = backgroundAlpha
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.inDock = inDock
        self.dock = dock
        self.console = console
        self.frameTabs = frameTabs
        self.styleSheet = styleSheet
        self.packages = packages
        self.mobile = mobile
    }
}

/// Rows of a mini console, user window or MXP frame, after its wrap
public struct WindowText: Sendable, Hashable {
    public struct Row: Sendable, Hashable {
        public var text: String
        /// A fg is always a colour, as the UI does not know the console's own; a bg of -1 is the window's
        public var runs: [ColorRun]
        public var prompt: Bool
        /// Carries on from the row above
        public var wrapped: Bool

        public init(text: String = "", runs: [ColorRun] = [], prompt: Bool = false, wrapped: Bool = false) {
            self.text = text
            self.runs = runs
            self.prompt = prompt
            self.wrapped = wrapped
        }
    }
    /// How many rows the console holds, and the one rows starts at, from 0
    public var lineCount: Int
    public var first: Int
    public var rows: [Row]

    /// The last rows a window's text is sent with unasked
    public static let recentRows = 300

    public init(lineCount: Int = 0, first: Int = 0, rows: [Row] = []) {
        self.lineCount = lineCount
        self.first = first
        self.rows = rows
    }
}

/// What a label shows, as THeadlessSession::LabelContent describes it: its geometry, background and font are its
/// ScriptWindowInfo's
public struct LabelInfo: Sendable, Hashable {
    public var name: String
    /// Qt rich text; empty while an image or movie shows
    public var text: String
    /// The file of a raster image while it shows, or of an SVG one, drawn under the text with the tint, rotation and
    /// shear
    public var image: String
    public var svg: Bool
    /// As ColorRun's, -1 for none, with its alpha from 0 to 255
    public var svgTint: Int
    public var svgTintAlpha: Int
    public var svgRotation: Double
    public var svgShearX: Double
    public var svgShearY: Double
    /// The file of a movie while it plays or is paused; the frame it shows while paused, -1 while it plays
    public var movie: String
    public var moviePaused: Bool
    public var movieFrame: Int
    /// In percent of the file's own speed
    public var movieSpeed: Int
    /// Empty for the file's own
    public var movieSize: Size
    public var toolTip: String
    public var clickThrough: Bool
    public var accessibleName: String
    public var accessibleButton: Bool
    /// How a screen reader is told of new text, as setLabelLiveRegion() gave it: "polite" or "assertive", empty for off
    public var liveRegion: String

    /// What a screen reader reads it as, as a progress bar's, as setLabelAccessibleValue() gave it: value, from min to
    /// max. Geyser gives a gauge's back label the gauge's value. None for a label without one
    public struct AccessibleValue: Sendable, Hashable {
        public var value: Double
        public var min: Double
        public var max: Double

        public init(value: Double = 0, min: Double = 0, max: Double = 100) {
            self.value = value
            self.min = min
            self.max = max
        }
    }
    public var accessibleValue: AccessibleValue?
    /// The label's own, which Mudlet does not interpret
    public var styleSheet: String

    public init(
        name: String = "", text: String = "", image: String = "", svg: Bool = false, svgTint: Int = -1,
        svgTintAlpha: Int = 255, svgRotation: Double = 0, svgShearX: Double = 0, svgShearY: Double = 0,
        movie: String = "", moviePaused: Bool = false, movieFrame: Int = -1, movieSpeed: Int = 100,
        movieSize: Size = .zero, toolTip: String = "", clickThrough: Bool = false, accessibleName: String = "",
        accessibleButton: Bool = false, liveRegion: String = "", accessibleValue: AccessibleValue? = nil,
        styleSheet: String = ""
    ) {
        self.name = name
        self.text = text
        self.image = image
        self.svg = svg
        self.svgTint = svgTint
        self.svgTintAlpha = svgTintAlpha
        self.svgRotation = svgRotation
        self.svgShearX = svgShearX
        self.svgShearY = svgShearY
        self.movie = movie
        self.moviePaused = moviePaused
        self.movieFrame = movieFrame
        self.movieSpeed = movieSpeed
        self.movieSize = movieSize
        self.toolTip = toolTip
        self.clickThrough = clickThrough
        self.accessibleName = accessibleName
        self.accessibleButton = accessibleButton
        self.liveRegion = liveRegion
        self.accessibleValue = accessibleValue
        self.styleSheet = styleSheet
    }
}

/// What a text box from createTextEdit() holds, as THeadlessSession::TextBoxContent describes it
public struct TextBoxInfo: Sendable, Hashable {
    public var name: String
    /// Plain text, lines split by newlines
    public var text: String
    /// The player cannot type in it; a script still sets its text
    public var readOnly: Bool
    /// Shown while it is empty
    public var placeholder: String
    /// The box's own, which Mudlet does not interpret
    public var styleSheet: String
    /// Tab moves on to the next control rather than typing a tab
    public var tabMovesFocus: Bool

    public init(name: String = "", text: String = "", readOnly: Bool = false, placeholder: String = "", styleSheet: String = "", tabMovesFocus: Bool = false) {
        self.name = name
        self.text = text
        self.readOnly = readOnly
        self.placeholder = placeholder
        self.styleSheet = styleSheet
        self.tabMovesFocus = tabMovesFocus
    }
}

/// A button on a button bar, or an entry of a button's menu, as THeadlessSession::Button describes it
public struct BarButton: Sendable, Hashable {
    /// Its action's id, which IEngine.pressButton(_:) takes
    public var id: Int
    public var name: String
    /// The icon's file, for IEngine.image(path:size:frame:); empty for none
    public var icon: String
    /// Its own, over its bar's; empty for a menu entry
    public var styleSheet: String
    /// A push-down button stays down, checked, from one press to the next
    public var pushDown: Bool
    public var checked: Bool
    /// A folder, whose press opens a menu of its children
    public var menu: Bool
    public var children: [BarButton]

    public init(id: Int = 0, name: String = "", icon: String = "", styleSheet: String = "", pushDown: Bool = false, checked: Bool = false, menu: Bool = false, children: [BarButton] = []) {
        self.id = id
        self.name = name
        self.icon = icon
        self.styleSheet = styleSheet
        self.pushDown = pushDown
        self.checked = checked
        self.menu = menu
        self.children = children
    }
}

/// A key and its modifiers as Qt's key event gives them, as THeadlessSession::keyBindings() lists them
public struct KeyBinding: Sendable, Hashable {
    public var key: Int
    public var modifiers: Int

    public init(key: Int = 0, modifiers: Int = 0) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// A bar of buttons a profile's scripts or packages made, as THeadlessSession::ButtonBar describes it
public struct ButtonBar: Sendable, Hashable {
    public var id: Int
    public var name: String
    public var styleSheet: String
    /// Upstream's enum name: top, left or right for the strip of the main console it is in, floating for a toolbar
    public var place: String
    public var vertical: Bool
    /// A horizontal bar fills each column top to bottom with this many buttons, a vertical one each row left to right
    public var columns: Int
    /// How many places of that grid are left empty before the first button
    public var fillerOffset: Int
    public var buttons: [BarButton]

    public init(id: Int = 0, name: String = "", styleSheet: String = "", place: String = "", vertical: Bool = false, columns: Int = 1, fillerOffset: Int = 0, buttons: [BarButton] = []) {
        self.id = id
        self.name = name
        self.styleSheet = styleSheet
        self.place = place
        self.vertical = vertical
        self.columns = columns
        self.fillerOffset = fillerOffset
        self.buttons = buttons
    }
}

/// A command a package's addCommand() added, as THeadlessSession::AddonCommand describes it; its pulse colours and
/// interval are left out
public struct AddonCommandInfo: Sendable, Hashable {
    /// What addCommand() returned, which IEngine.activateCommand(_:) takes
    public var id: Int
    /// Empty for one no package's code added
    public var package: String
    public var name: String
    public var icon: String
    public var tooltip: String
    /// The submenus it sits in, separated by '/', and its shortcut as the script wrote it; both empty off the menu
    public var menuPath: String
    public var shortcut: String
    public var onMenu: Bool
    public var onToolbar: Bool
    public var enabled: Bool
    public var checkable: Bool
    public var checked: Bool
    public var pinned: Bool
    public var pulse: Bool

    public init(
        id: Int = 0, package: String = "", name: String = "", icon: String = "", tooltip: String = "",
        menuPath: String = "", shortcut: String = "", onMenu: Bool = false, onToolbar: Bool = false,
        enabled: Bool = true, checkable: Bool = false, checked: Bool = false, pinned: Bool = false, pulse: Bool = false
    ) {
        self.id = id
        self.package = package
        self.name = name
        self.icon = icon
        self.tooltip = tooltip
        self.menuPath = menuPath
        self.shortcut = shortcut
        self.onMenu = onMenu
        self.onToolbar = onToolbar
        self.enabled = enabled
        self.checkable = checkable
        self.checked = checked
        self.pinned = pinned
        self.pulse = pulse
    }
}

/// The main window's area: the size the UI gave (empty for none), the main console's grid in characters, where its
/// text goes in pixels, which is the area less the borders scripts set, and the colour of those borders
/// (setBorderColor(), as ColorRun's: ColorRun.rgbFlag | 0xRRGGBB, -1 for none); and whether the profile's scripts lay
/// out for a main window of any shape (setAdaptiveLayout())
public struct MainArea: Sendable, Hashable {
    public var size: Size
    public var grid: Size
    public var textRect: Rect
    public var borderColor: Int
    public var adaptive: Bool

    /// What a package's code set for the whole profile: a border, the main background image or a style sheet
    /// (borderTop, borderRight, borderBottom, borderLeft, backgroundImage, appStyleSheet or profileStyleSheet), the
    /// packages that set it last, sorted, and whether one of them declares an interface that fits a phone. Only those
    /// a package set, in that order
    public struct Look: Sendable, Hashable {
        public var look: String
        public var packages: [String]
        public var mobile: Bool

        public init(look: String = "", packages: [String] = [], mobile: Bool = true) {
            self.look = look
            self.packages = packages
            self.mobile = mobile
        }
    }
    public var looks: [Look]

    public init(size: Size = .zero, grid: Size = .zero, textRect: Rect = .zero, borderColor: Int = -1, adaptive: Bool = false, looks: [Look] = []) {
        self.size = size
        self.grid = grid
        self.textRect = textRect
        self.borderColor = borderColor
        self.adaptive = adaptive
        self.looks = looks
    }
}

/// The map the game offers for download (GMCP's Client.Map), and how the download IEngine.downloadMap() began goes
public struct MapDownload: Sendable, Hashable {
    public enum State: Sendable, Hashable { case none, downloading, loaded, failed, cancelled }
    public var offered: Bool
    /// The offered URL's host alone: never its user name, password, path or query
    public var host: String
    /// none until a download is asked for since the profile loaded; cancelled once IEngine.cancelMapDownload()
    /// stopped it
    public var state: State
    /// While downloading, what Mudlet's progress dialog says, and how far it has got of maximum: 0 until its progress
    /// starts, then Mudlet's guess of 4000000 bytes until the server says the size, so value can pass it
    public var label: String
    public var value: Int
    public var maximum: Int
    /// While downloading, until it has arrived and is being loaded
    public var cancelable: Bool
    /// Why it failed, as Mudlet said in the console, with no more of any URL than its scheme and host
    public var error: String

    public init(offered: Bool = false, host: String = "", state: State = .none, label: String = "", value: Int = 0, maximum: Int = 0, cancelable: Bool = false, error: String = "") {
        self.offered = offered
        self.host = host
        self.state = state
        self.label = label
        self.value = value
        self.maximum = maximum
        self.cancelable = cancelable
        self.error = error
    }
}

/// A map file IEngine.loadMapFile or saveMapFile loads or saves, how far it is, and how it ended
public struct MapFile: Sendable, Hashable {
    public enum Operation: Sendable, Hashable { case load, save }
    public enum State: Sendable, Hashable { case running, done, failed, cancelled }
    public var operation: Operation
    public var state: State
    /// While running, what Mudlet's progress dialog says and how many rooms of maximum it has gone through: empty and
    /// 0 for a binary map, which shows none, and until a JSON or XML map's progress starts
    public var label: String
    public var value: Int
    public var maximum: Int
    /// While running, once a JSON map's progress has started: an XML or binary map cannot be stopped
    public var cancelable: Bool
    /// Why it failed, as Mudlet says; the main console says more
    public var error: String

    public init(operation: Operation = .load, state: State = .running, label: String = "", value: Int = 0, maximum: Int = 0, cancelable: Bool = false, error: String = "") {
        self.operation = operation
        self.state = state
        self.label = label
        self.value = value
        self.maximum = maximum
        self.cancelable = cancelable
        self.error = error
    }
}

/// A replay playing in the profile, as the GUI's replay toolbar shows it: held by IEngine.setReplayPaused(_:), and how
/// many times its recorded pace it plays at, 1 to 1024; 0 with none playing
public struct Replay: Sendable, Hashable {
    public var playing: Bool
    public var paused: Bool
    public var speed: Int

    public init(playing: Bool = false, paused: Bool = false, speed: Int = 0) {
        self.playing = playing
        self.paused = paused
        self.speed = speed
    }
}

/// Whether the profile has set a sound, music or video going since it loaded, and the main window's mutes, which are
/// every profile's: the sounds scripts play (Mudlet's muteMediaAPI) and those the game sends (muteMediaGame)
public struct Sounds: Sendable, Hashable {
    public var played: Bool
    public var scriptsMuted: Bool
    public var gameMuted: Bool

    public init(played: Bool = false, scriptsMuted: Bool = false, gameMuted: Bool = false) {
        self.played = played
        self.scriptsMuted = scriptsMuted
        self.gameMuted = gameMuted
    }
}

/// The game's certificate the profile's last secure connection was refused for, as
/// THeadlessSession::RefusedCertificate
public struct RefusedCertificate: Sendable, Hashable {
    public var issuedTo: String
    public var issuer: String
    /// None where Qt's QDateTime is invalid
    public var expires: Date?
    public var serial: String
    public var expired: Bool
    public var selfSigned: Bool
    /// Any other error, which only sslIgnoreAll lets past
    public var others: Bool
    /// In Qt's words, English
    public var errors: [String]

    public init(issuedTo: String = "", issuer: String = "", expires: Date? = nil, serial: String = "", expired: Bool = false, selfSigned: Bool = false, others: Bool = false, errors: [String] = []) {
        self.issuedTo = issuedTo
        self.issuer = issuer
        self.expires = expires
        self.serial = serial
        self.expired = expired
        self.selfSigned = selfSigned
        self.others = others
        self.errors = errors
    }
}

/// A room a map frame drew, at its middle in the frame's pixels
public struct MapRoomPlace: Sendable, Hashable {
    public var id: Int
    public var position: Point
    public var name: String

    public init(id: Int = 0, position: Point = .zero, name: String = "") {
        self.id = id
        self.position = position
        self.name = name
    }
}

/// What a map frame laid out, as THeadlessSession::mapView() says, and the last IEngine.moveMap it draws
public struct MapViewInfo: Sendable, Hashable {
    public var area: Int
    public var areaName: String
    public var level: Int
    /// Rooms across the frame's narrow side, and the least and most IEngine.moveMap zooms to
    public var zoom: Double
    public var minZoom: Double
    public var maxZoom: Double
    public var following: Bool
    public var playerRoom: Int
    /// A room's cell in the frame's pixels
    public var roomSize: Double
    /// The seq of the last IEngine.moveMap on this map that the frame draws, 0 for none
    public var moved: Int64
    public var rooms: [MapRoomPlace]
    /// The levels of the area that have rooms, lowest first
    public var levels: [Int]

    public init(area: Int = 0, areaName: String = "", level: Int = 0, zoom: Double = 0, minZoom: Double = 0, maxZoom: Double = 0, following: Bool = true, playerRoom: Int = 0, roomSize: Double = 0, moved: Int64 = 0, rooms: [MapRoomPlace] = [], levels: [Int] = []) {
        self.area = area
        self.areaName = areaName
        self.level = level
        self.zoom = zoom
        self.minZoom = minZoom
        self.maxZoom = maxZoom
        self.following = following
        self.playerRoom = playerRoom
        self.roomSize = roomSize
        self.moved = moved
        self.rooms = rooms
        self.levels = levels
    }
}

/// A contributor's part of the map info box (THeadlessSession::mapInfo()), its colour as #rrggbb
public struct MapInfoLine: Sendable, Hashable {
    public var text: String
    public var bold: Bool
    public var italic: Bool
    public var color: String

    public init(text: String = "", bold: Bool = false, italic: Bool = false, color: String = "") {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.color = color
    }
}

/// The map info box of a map frame, which the frame's picture leaves out for the UI to show as text: no box with no
/// lines; its background as #rrggbb, with its alpha from 0 to 255
public struct MapInfo: Sendable, Hashable {
    public var lines: [MapInfoLine]
    public var background: String
    public var backgroundAlpha: Int

    public init(lines: [MapInfoLine] = [], background: String = "", backgroundAlpha: Int = 255) {
        self.lines = lines
        self.background = background
        self.backgroundAlpha = backgroundAlpha
    }
}

/// The profile's 2D map as its mapper window shows it, its size the window's in pixels, so that a point of it is a
/// point of the window, with the PNG at that size times IEngine.setMapScale's scale; or the app's own map, whose size
/// is in the map's pixels as IEngine.setAppMapSize asked for it, with the PNG at that size times the scale asked for
public struct MapFrame: Sendable, Hashable {
    public var png: Data
    public var size: Size
    /// Whether the map is only viewed, not edited
    public var viewOnly: Bool
    /// None where the frame showed no area
    public var view: MapViewInfo?
    public var info: MapInfo

    public init(png: Data = Data(), size: Size = .zero, viewOnly: Bool = true, view: MapViewInfo? = nil, info: MapInfo = MapInfo()) {
        self.png = png
        self.size = size
        self.viewOnly = viewOnly
        self.view = view
        self.info = info
    }
}

/// A room of the map that IEngine.findRooms found: its id, its name, its area's id and name, how the text matched it,
/// and the fewest exits from the player's room to it, -1 for no way there
public struct RoomMatch: Sendable, Hashable {
    /// The name is the text, ignoring case, or starts with it, or holds it; or the text is the room's id
    public enum Match: Sendable, Hashable { case exact, prefix, contains, id }
    public var id: Int
    public var name: String
    public var areaId: Int
    public var area: String
    public var match: Match
    public var steps: Int

    public init(id: Int = 0, name: String = "", areaId: Int = 0, area: String = "", match: Match = .contains, steps: Int = -1) {
        self.id = id
        self.name = name
        self.areaId = areaId
        self.area = area
        self.match = match
        self.steps = steps
    }
}

/// What IEngine.findRooms found, best first (RoomMatch.Match in order, with id as exact, then the rooms in the player's
/// area, then the fewest steps, then by name and id); more when there were more than maxRooms
public struct RoomList: Sendable, Hashable {
    public static let maxRooms = 100
    public var rooms: [RoomMatch]
    public var more: Bool

    public init(rooms: [RoomMatch] = [], more: Bool = false) {
        self.rooms = rooms
        self.more = more
    }
}

/// A way out of a room: one of the twelve directions, "n" to "out", or a special exit's command
public struct RoomExitInfo: Sendable, Hashable {
    public var direction: String
    public var to: Int
    public var toName: String
    public var locked: Bool

    public init(direction: String = "", to: Int = 0, toName: String = "", locked: Bool = false) {
        self.direction = direction
        self.to = to
        self.toName = toName
        self.locked = locked
    }
}

/// A room of the map, as IEngine.roomInfo gives it; steps as RoomMatch's
public struct RoomDetails: Sendable, Hashable {
    public var id: Int
    public var name: String
    public var areaId: Int
    public var area: String
    public var x: Int
    public var y: Int
    public var z: Int
    public var steps: Int
    public var exits: [RoomExitInfo]
    /// What the map's editing sets: the symbol drawn on it, its environment and the colour that draws, as #rrggbb, its
    /// weight for the speedwalk and whether the speedwalk avoids it
    public var symbol: String
    public var env: Int
    public var color: String
    public var weight: Int
    public var locked: Bool

    public init(id: Int = 0, name: String = "", areaId: Int = 0, area: String = "", x: Int = 0, y: Int = 0, z: Int = 0, steps: Int = -1, exits: [RoomExitInfo] = [], symbol: String = "", env: Int = -1, color: String = "", weight: Int = 1, locked: Bool = false) {
        self.id = id
        self.name = name
        self.areaId = areaId
        self.area = area
        self.x = x
        self.y = y
        self.z = z
        self.steps = steps
        self.exits = exits
        self.symbol = symbol
        self.env = env
        self.color = color
        self.weight = weight
        self.locked = locked
    }
}

/// An environment a room of the map can be given, with the colour it draws rooms in, as #rrggbb
public struct MapEnvInfo: Sendable, Hashable {
    public var env: Int
    public var color: String

    public init(env: Int = 0, color: String = "") {
        self.env = env
        self.color = color
    }
}

/// An area of the map that has rooms
public struct MapAreaInfo: Sendable, Hashable {
    public var id: Int
    public var name: String

    public init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
    }
}

/// A trigger, alias, script, timer, key or button of the profile, as the desktop's script editor lists it
public struct ScriptItemInfo: Sendable, Hashable {
    public var id: Int
    /// 0 for the top level
    public var parent: Int
    public var name: String
    public var folder: Bool
    /// Switched on, whether or not it can run
    public var enabled: Bool
    /// Runs: switched on, compiled, and in folders that run
    public var active: Bool
    /// The package or module it came with; empty for the player's own
    public var package: String
    /// Why it cannot run, as plain text
    public var error: String
    /// What a list shows under the name, as plain text: its patterns, event handlers, time, key or command
    public var summary: String
    /// The folder a module's items came in, which Mudlet neither moves nor deletes; only a list says so
    public var pinned: Bool

    public init(id: Int = 0, parent: Int = 0, name: String = "", folder: Bool = false, enabled: Bool = false, active: Bool = false, package: String = "", error: String = "", summary: String = "", pinned: Bool = false) {
        self.id = id
        self.parent = parent
        self.name = name
        self.folder = folder
        self.enabled = enabled
        self.active = active
        self.package = package
        self.error = error
        self.summary = summary
        self.pinned = pinned
    }
}

/// A package the profile has installed, as the desktop's Package Manager lists it: all but name empty for one that
/// gave no details
public struct PackageInfo: Sendable, Hashable {
    public var name: String
    public var title: String
    public var author: String
    public var version: String
    /// Markdown, with $packagePath already standing for the package's folder
    public var description: String
    /// The icon's file, for IEngine.image; empty for none
    public var icon: String
    /// Its config.lua, setPackageInfo() or setModuleInfo() declares an interface that fits a phone (mobile = [[yes]])
    public var mobile: Bool

    public init(name: String = "", title: String = "", author: String = "", version: String = "", description: String = "", icon: String = "", mobile: Bool = false) {
        self.name = name
        self.title = title
        self.author = author
        self.version = version
        self.description = description
        self.icon = icon
        self.mobile = mobile
    }
}

/// What IEngine.installPackage did, as THeadlessSession::PackageResult says it
public enum PackageInstallResult: Sendable, Hashable { case installed, installedWithErrors, alreadyInstalled, failed }

/// An entry of the editor's error console, as THeadlessSession::ErrorConsoleEntry gives it: a Lua error, a
/// printError() or, for debug, a debugc(). kind and item are the trigger, alias, script, timer, key or button that
/// raised it, as ScriptItemInfo names them, empty and 0 where Mudlet names none the editor shows; line is the line of
/// its Lua the message names, 0 for none. n counts the profile's entries from 1; at is when, in ms since the epoch
public struct ErrorConsoleEntry: Sendable, Hashable {
    public var n: Int64
    public var at: Int64
    public var debug: Bool
    public var object: String
    public var function: String
    public var event: String
    public var message: String
    public var kind: String
    public var item: Int
    public var line: Int

    public init(n: Int64 = 0, at: Int64 = 0, debug: Bool = false, object: String = "", function: String = "", event: String = "", message: String = "", kind: String = "", item: Int = 0, line: Int = 0) {
        self.n = n
        self.at = at
        self.debug = debug
        self.object = object
        self.function = function
        self.event = event
        self.message = message
        self.kind = kind
        self.item = item
        self.line = line
    }
}
