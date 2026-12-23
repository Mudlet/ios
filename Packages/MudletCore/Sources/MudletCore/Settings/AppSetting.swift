import Foundation

/// The app's settings, as Android's `data/Settings.kt` has them and under its keys, which are stored names. A
/// `isMudlet` one is each game's own, kept by Mudlet with its profile: here it is only what a game added in the app is
/// given as it first loads (`ProfileSettings`). A new setting is a member here and in `all`.
public enum AppSetting {
    /// The console's text size in points at the default Dynamic Type size, which scales it. The key says "sp" as
    /// Android's does: it is a stored name.
    public static let textSize = Setting<Int>.int("textSizeSp", default: 14, range: 6...32)

    /// "Font": what the main console draws the game's text in, the id of a `ConsoleFontChoice`, as Android stores it.
    /// A script's `setFont()` leaves it alone (`docs/divergences.md`, "The main console's font").
    public static let consoleFont = Setting<String>.text("consoleFont", default: ConsoleFontChoice.device.id)

    /// "Read new text aloud": new game lines are announced while VoiceOver is on, as Mudlet's own setting has it.
    public static let readNewText = Setting<Bool>.bool("announceIncomingText", default: true, mudlet: true)

    /// "Scripts speak through VoiceOver": while VoiceOver is on and the app is on screen, what scripts speak with
    /// `ttsSpeak()` and `ttsQueue()` is said by VoiceOver, after what it is saying, rather than by the speech
    /// synthesizer over it. For every game. Android's key, as the concept is the same.
    public static let scriptSpeechThroughScreenReader = Setting<Bool>.bool("scriptSpeechThroughTalkBack", default: true)

    /// "Tell games I use a screen reader", in telnet's MTTS and NEW-ENVIRON.
    public static let advertiseScreenReader = Setting<Bool>.bool("advertiseScreenReader", default: false, mudlet: true)

    /// What becomes of the blank lines a game sends.
    public static let blankLines = Setting<BlankLines>.choice("blankLinesBehaviour", default: .show, mudlet: true)

    /// "Switch between input line and main window using": the hardware key that moves between the line and the text.
    public static let caretKey = Setting<CaretKey>.choice("caretShortcut", default: .none, mudlet: true)

    /// Whether to join the lines a game wraps itself, at `undoWrapWidth`, so triggers see them whole.
    public static let undoWrap = Setting<Bool>.bool("undoServerWrap", default: false, mudlet: true)

    /// The column a game wraps its lines at, for `undoWrap`.
    public static let undoWrapWidth = Setting<Int>.int(
        "undoServerWrapWidth", default: 80, range: 20...500, mudlet: true)

    // Desktop Mudlet's "Display Border": the room kept free around the main console, which setBorderTop() and the like
    // set, in Mudlet's pixels and in Mudlet's range (Host::scmMaxBorderSize). Only a game's page has them
    public static let borderTop = border("borderTop")
    public static let borderBottom = border("borderBottom")
    public static let borderLeft = border("borderLeft")
    public static let borderRight = border("borderRight")

    /// The four borders, in the order desktop Mudlet's preferences list them.
    public static let borders = [borderTop, borderBottom, borderLeft, borderRight]

    /// The lines of the game's text the profile's main console keeps, which its scripts read, desktop Mudlet's "Main
    /// display size". The app gives a game it adds a tenth of Mudlet's, as Android does. From Mudlet's least, 100, to
    /// the most this device keeps (`ScrollbackBudget`), as desktop Mudlet's preferences go up to what the computer's
    /// memory holds and Android's to its `EngineScrollback`.
    public static let consoleBufferSize = Setting<Int>.int(
        "consoleBufferSize", default: 10_000, range: 100...mostLines, mudlet: true, mudletDefault: 100_000)

    /// The most lines of scrollback this device keeps, the top of `consoleBufferSize` and of its slider
    static let mostLines = ScrollbackBudget.maxLines(
        totalMemBytes: Int64(clamping: ProcessInfo.processInfo.physicalMemory), lowRamDevice: false)

    /// Desktop Mudlet's "Use maximum lines possible".
    public static let useMaxConsoleBufferSize = Setting<Bool>.bool(
        "useMaxConsoleBufferSize", default: false, mudlet: true)

    /// Which of the commands the player sends show in the game's text.
    public static let showSentText = Setting<SentText>.choice("showSentText", default: .script, mudlet: true)

    /// Whether each line sent ends with a line feed alone rather than a carriage return and a line feed.
    public static let unixLineEndings = Setting<Bool>.bool("inputLineStrictUnixEndings", default: false, mudlet: true)

    /// Desktop Mudlet's "Auto clear the input line after you sent text". Mudlet starts a profile with it off; the app
    /// starts a game with it on, as Android does.
    public static let clearInputAfterSend = Setting<Bool>.bool(
        "autoClearInputLine", default: true, mudlet: true, mudletDefault: false)

    /// The text a sent line is split into commands at, as Mudlet's ";;"; none splits nothing.
    public static let commandSeparator = Setting<String>.text(
        "commandSeparator", default: ";;", mudlet: true, blankAllowed: true)

    /// Whether a command brought back from the history is selected whole, so what is typed next replaces it.
    public static let highlightHistory = Setting<Bool>.bool("highlightHistory", default: true, mudlet: true)

    /// "Show passwords as you type them": no masked field when the game hides what is typed.
    public static let showPasswords = Setting<Bool>.bool("disablePasswordMasking", default: false, mudlet: true)

    /// "React to all keybindings on the same key".
    public static let runAllKeyBindings = Setting<Bool>.bool("runAllKeyMatches", default: false, mudlet: true)

    /// Whether Mudlet asks to switch to a secure connection when a game offers one.
    public static let offerSecureConnection = Setting<Bool>.bool("askTlsAvailable", default: true, mudlet: true)

    /// "Server data encoding", by Mudlet's name for it.
    public static let serverEncoding = Setting<String>.text("serverEncoding", default: "UTF-8", mudlet: true)

    // The game protocols Mudlet speaks, with Mudlet's defaults
    public static let gmcp = Setting<Bool>.bool("enableGMCP", default: true, mudlet: true)
    public static let msdp = Setting<Bool>.bool("enableMSDP", default: false, mudlet: true)
    public static let mssp = Setting<Bool>.bool("enableMSSP", default: true, mudlet: true)
    public static let msp = Setting<Bool>.bool("enableMSP", default: true, mudlet: true)
    public static let mxp = Setting<Bool>.bool("enableMXP", default: true, mudlet: true)
    public static let mtts = Setting<Bool>.bool("enableMTTS", default: true, mudlet: true)
    public static let mnes = Setting<Bool>.bool("enableMNES", default: false, mudlet: true)
    public static let naws = Setting<Bool>.bool("enableNAWS", default: true, mudlet: true)
    public static let charset = Setting<Bool>.bool("enableCHARSET", default: true, mudlet: true)
    public static let newEnviron = Setting<Bool>.bool("enableNEWENVIRON", default: true, mudlet: true)

    /// "Blinking text": pulsing, as desktop Mudlet draws it; off, drawn steady in italics.
    public static let blinkText = Setting<Bool>.bool("enableBlinkText", default: false, mudlet: true)

    /// "Links from the game (OSC 8)".
    public static let gameLinks = Setting<Bool>.bool("enableOSC8Hyperlinks", default: true, mudlet: true)

    /// Desktop Mudlet's "Notify on new data": new text while the app is in the background asks for the player's
    /// attention, which the app's "new game text" notification shows.
    public static let alertOnNewData = Setting<Bool>.bool("alertOnNewData", default: true, mudlet: true)

    /// Whether the sounds, music and videos a game plays are named in its text as they start and stop.
    public static let closedCaptions = Setting<Bool>.bool("enableClosedCaption", default: false, mudlet: true)

    // The workarounds desktop Mudlet has under "Special options", for games that need them
    public static let forceCompressionOff = Setting<Bool>.bool(
        "specialForceCompressionOff", default: false, mudlet: true)
    public static let forceGaOff = Setting<Bool>.bool("specialForceGAOff", default: false, mudlet: true)
    /// Desktop Mudlet's "Fix unnecessary linebreaks on GA servers", which Mudlet turns on for the IRE games as it first
    /// loads their profile.
    public static let fixLinebreaks = Setting<Bool>.bool("fixUnnecessaryLinebreaks", default: false, mudlet: true)
    public static let versionInTerminalType = Setting<Bool>.bool("versionInTTYPE", default: false, mudlet: true)
    public static let forceMxpOn = Setting<Bool>.bool("specialForceMXPProcessorOn", default: false, mudlet: true)
    public static let lazyTriggerVariables = Setting<Bool>.bool("lazyCaptureGlobals", default: true, mudlet: true)

    /// Whether a script's errors are also shown in the game's text, as well as in the error console.
    public static let showScriptErrors = Setting<Bool>.bool("echoLuaErrors", default: false, mudlet: true)

    // Desktop Mudlet's "Log options": what a new log of the game is written as and named
    public static let logInHtml = Setting<Bool>.bool("logInHTML", default: false, mudlet: true)
    public static let logTimestamps = Setting<Bool>.bool("logTimestamps", default: false, mudlet: true)
    public static let logNameFormat = Setting<LogNameFormat>.choice(
        "logFileNameFormat", default: .dateAndTime, mudlet: true)
    /// The log's name for `LogNameFormat.named`, without its extension; none is Mudlet's "logfile".
    public static let logFileName = Setting<String>.text("logFileName", default: "", mudlet: true, blankAllowed: true)

    // The certificate errors a secure connection lets past, under "TLS/SSL secure connection" in desktop Mudlet
    public static let acceptExpiredCertificate = Setting<Bool>.bool("sslIgnoreExpired", default: false, mudlet: true)
    public static let acceptSelfSignedCertificate = Setting<Bool>.bool(
        "sslIgnoreSelfSigned", default: false, mudlet: true)
    public static let acceptAnyCertificate = Setting<Bool>.bool("sslIgnoreAll", default: false, mudlet: true)

    // Whether the game may install its own packages (its interface) and play its own sounds and music over GMCP
    public static let gameInstallsPackages = Setting<Bool>.bool("acceptServerGUI", default: true, mudlet: true)
    public static let gamePlaysMedia = Setting<Bool>.bool("acceptServerMedia", default: true, mudlet: true)

    // Desktop Mudlet's mutes, under its toolbar's Sound button
    public static let muteScripts = Setting<Bool>.bool("muteMediaAPI", default: false, mudlet: true)
    public static let muteGame = Setting<Bool>.bool("muteMediaGame", default: false, mudlet: true)

    // The game's text colours, as 0xRRGGBB, with Mudlet's own: the colour of text a game gives none, the console's
    // background, the colours the commands sent show in, then the sixteen ANSI ones by the names color_table has
    public static let foregroundColour = Setting<Int>.colour("foregroundColor", default: 0xC0C0C0)
    public static let backgroundColour = Setting<Int>.colour("backgroundColor", default: 0x000000)
    public static let commandForegroundColour = Setting<Int>.colour("commandForegroundColor", default: 0x717100)
    public static let commandBackgroundColour = Setting<Int>.colour("commandBackgroundColor", default: 0x000000)
    public static let ansiColours: [Setting<Int>] = ansiColourDefaults.map { .colour($0.key, default: $0.rgb) }

    /// Every colour the colours page has, which its reset puts back to Mudlet's.
    public static let colours =
        [foregroundColour, backgroundColour, commandForegroundColour, commandBackgroundColour] + ansiColours

    /// "Let the game change colours": the game may redefine the sixteen ANSI colours, by OSC P, and reset them, by
    /// OSC R.
    public static let gameChangesColours = Setting<Bool>.bool("serverMayRedefineColors", default: false, mudlet: true)

    // The 2D map's view options, as desktop Mudlet's Mapper tab has them and with its defaults
    public static let mapRoomSize = Setting<Int>.int("mapRoomSize", default: 5, range: 1...11, mudlet: true)
    public static let mapExitSize = Setting<Int>.penSize("mapExitSize")
    public static let mapRoomBorders = Setting<Bool>.bool("mapShowRoomBorders", default: true, mudlet: true)
    public static let mapRoomBorderSize = Setting<Int>.penSize("mapRoomBorderSize")
    public static let mapLargeAreaExitArrows = Setting<Bool>.bool(
        "mapLargeAreaExitArrows", default: false, mudlet: true)

    /// How the map marks the player's room, with the marker's sizes in percent and the colours of `.customRing`.
    public static let playerRoomStyle = Setting<PlayerRoomStyle>.choice(
        "mapPlayerRoomStyle", default: .original, mudlet: true)
    public static let playerRoomOuterDiameter = Setting<Int>.int(
        "mapPlayerRoomOuterDiameter", default: 120, range: 50...200, mudlet: true)
    public static let playerRoomInnerDiameter = Setting<Int>.int(
        "mapPlayerRoomInnerDiameter", default: 70, range: 0...96, mudlet: true)
    public static let playerRoomOuterColour = Setting<Int>.colour("mapPlayerRoomOuterColor", default: 0xFF0000)
    public static let playerRoomInnerColour = Setting<Int>.colour("mapPlayerRoomInnerColor", default: 0xFFFFFF)

    // The map's colours, as desktop Mudlet's Mapper colors tab has them: the background, the exits, the room borders,
    // overlapping rooms' borders, the levels below and above, the grid, then the sixteen default environments'
    public static let mapBackgroundColour = Setting<Int>.colour("mapBackgroundColor", default: 0x000000)
    public static let mapLinkColour = Setting<Int>.colour("mapLinkColor", default: 0xC0C0C0)
    public static let mapRoomBorderColour = Setting<Int>.colour("mapRoomBorderColor", default: 0xC0C0C0)
    public static let mapCollisionBorderColour = Setting<Int>.colour("mapRoomCollisionBorderColor", default: 0xFFFF00)
    public static let mapLowerLevelColour = Setting<Int>.colour("mapLowerLevelColor", default: 0x808080)
    public static let mapUpperLevelColour = Setting<Int>.colour("mapUpperLevelColor", default: 0xFFFFFF)
    public static let mapGridColour = Setting<Int>.colour("mapGridColor", default: 0xD3D3D3)
    public static let mapAnsiColours: [Setting<Int>] = ansiColourDefaults.map {
        .colour("map" + $0.key.prefix(1).uppercased() + $0.key.dropFirst(), default: $0.rgb)
    }

    /// The map colours desktop Mudlet's "Reset all colors to default" on its Mapper colors tab puts back.
    public static let mapColours =
        [
            mapBackgroundColour, mapLinkColour, mapRoomBorderColour, mapCollisionBorderColour, mapLowerLevelColour,
            mapUpperLevelColour, mapGridColour,
        ] + mapAnsiColours

    /// Whether the first run with VoiceOver on has asked about `advertiseScreenReader` yet.
    public static let screenReaderOffered = Setting<Bool>.bool("screenReaderOffered", default: false)

    /// "See-through map and text": the profile's map, faint, behind the game's text.
    public static let mapBehindText = Setting<Bool>.bool("mapBehindText", default: false)

    /// "Map in the corner": with `mapBehindText` off, the profile's map small in a corner of the game's text.
    public static let mapInCorner = Setting<Bool>.bool("mapInCorner", default: true)

    /// "Movement pad": the game screen's keys for walking with one thumb.
    public static let movementPad = Setting<Bool>.bool("movementPad", default: true)

    /// "Movement pad design". Stored by Android's constant names, so those are stored names.
    public static let movementPadDesign = Setting<MovementPadDesign>.choice("movementPadDesign", default: .swipe)

    /// "Movement pad side": the edge the pad keeps to, left and right whatever the language's direction.
    public static let movementPadSide = Setting<MovementPadSide>.choice("movementPadSide", default: .right)

    /// "Movement pad over the text": see-through, where the player drags it, rather than in a band under the input
    /// line.
    public static let movementPadOverText = Setting<Bool>.bool("movementPadOverText", default: true)

    /// "Map beside the text": on a wide screen, the profile's map beside the game's text, as desktop's docked mapper.
    public static let mapBesideText = Setting<Bool>.bool("mapBesideText", default: true)

    /// "Show game text in notifications": a game's newest line on its "new game text" notification, not only the count.
    public static let gameTextInNotifications = Setting<Bool>.bool("notificationGameText", default: false)

    /// "Script editor design": the script editor the library opens as, the current one or one of the three Android tries
    /// beside it. Stored by Android's constant names, so those are stored names.
    public static let scriptEditorDesign = Setting<ScriptEditorDesign>.choice("scriptEditorDesign", default: .current)

    public static let all: [any AnySetting] =
        [
            textSize, consoleFont, readNewText, advertiseScreenReader, blankLines, caretKey, undoWrap, undoWrapWidth,
            consoleBufferSize, useMaxConsoleBufferSize, showSentText, unixLineEndings, clearInputAfterSend,
            commandSeparator, highlightHistory, showPasswords, runAllKeyBindings, offerSecureConnection,
            serverEncoding, gmcp, msdp, mssp, msp, mxp, mtts, mnes, naws, charset, newEnviron, closedCaptions,
            blinkText, gameLinks, alertOnNewData, borderTop, borderBottom, borderLeft, borderRight,
            forceCompressionOff, forceGaOff, fixLinebreaks, versionInTerminalType, forceMxpOn, lazyTriggerVariables,
            showScriptErrors, logInHtml, logTimestamps, logNameFormat, logFileName, acceptExpiredCertificate,
            acceptSelfSignedCertificate, acceptAnyCertificate, gameInstallsPackages, gamePlaysMedia, muteScripts,
            muteGame, gameChangesColours,
        ] + colours
        + [
            mapRoomSize, mapExitSize, mapRoomBorders, mapRoomBorderSize, mapLargeAreaExitArrows, playerRoomStyle,
            playerRoomOuterDiameter, playerRoomInnerDiameter, playerRoomOuterColour, playerRoomInnerColour,
        ] + mapColours
        + [
            screenReaderOffered, scriptSpeechThroughScreenReader, mapBehindText, mapInCorner, movementPad,
            movementPadDesign, movementPadSide, movementPadOverText, mapBesideText, gameTextInNotifications,
            scriptEditorDesign,
        ]

    /// The settings Mudlet keeps with each profile, whose app values a game added in the app is given.
    public static let mudletSettings = all.filter(\.isMudlet)

    /// Those of `mudletSettings` that Mudlet reads only as a game connects (as it negotiates telnet's options, or
    /// makes a secure connection), so that one changed while the game is connected waits for its next connection.
    public static let readAsItConnects: Set<String> = Set(
        [
            offerSecureConnection, gmcp, msdp, mssp, msp, mxp, mtts, mnes, naws, charset, newEnviron,
            forceCompressionOff, forceGaOff, versionInTerminalType, acceptExpiredCertificate,
            acceptSelfSignedCertificate, acceptAnyCertificate,
        ].map(\.key))

    private static let maxBorder = 1_000_000

    private static func border(_ key: String) -> Setting<Int> {
        .int(key, default: 0, range: -maxBorder...maxBorder, mudlet: true)
    }

    private static let ansiColourDefaults: [(key: String, rgb: Int)] = [
        ("ansiBlack", 0x000000), ("ansiRed", 0x800000), ("ansiGreen", 0x008000), ("ansiYellow", 0x808000),
        ("ansiBlue", 0x000080), ("ansiMagenta", 0x800080), ("ansiCyan", 0x008080), ("ansiWhite", 0xC0C0C0),
        ("ansiLightBlack", 0x808080), ("ansiLightRed", 0xFF0000), ("ansiLightGreen", 0x00FF00),
        ("ansiLightYellow", 0xFFFF00), ("ansiLightBlue", 0x0000FF), ("ansiLightMagenta", 0xFF00FF),
        ("ansiLightCyan", 0x00FFFF), ("ansiLightWhite", 0xFFFFFF),
    ]
}

/// The values Mudlet's `setConfig("blankLinesBehaviour", ...)` takes.
public enum BlankLines: String, SettingChoice {
    case show = "SHOW"
    case hide = "HIDE"
    case space = "SPACE"

    public var mudletValue: String {
        switch self {
        case .show: "show"
        case .hide: "hide"
        case .space: "replacewithspace"
        }
    }
}

/// The values `setConfig("mapPlayerRoomStyle", ...)` takes, in the order of desktop Mudlet's list.
public enum PlayerRoomStyle: String, SettingChoice {
    case original = "ORIGINAL"
    case redRing = "RED_RING"
    case blueYellowRing = "BLUE_YELLOW_RING"
    case customRing = "CUSTOM_RING"

    public var mudletValue: String {
        switch self {
        case .original: "original"
        case .redRing: "redRing"
        case .blueYellowRing: "blueYellowRing"
        case .customRing: "customRing"
        }
    }
}

/// The values `setConfig("caretShortcut", ...)` takes.
public enum CaretKey: String, SettingChoice {
    case none = "NONE"
    case tab = "TAB"
    case ctrlTab = "CTRL_TAB"
    case f6 = "F6"

    public var mudletValue: String {
        switch self {
        case .none: "none"
        case .tab: "tab"
        case .ctrlTab: "ctrltab"
        case .f6: "f6"
        }
    }
}

/// The values `setConfig("showSentText", ...)` takes; `.script` shows them unless a script sends them hidden.
public enum SentText: String, SettingChoice {
    case script = "SCRIPT"
    case always = "ALWAYS"
    case never = "NEVER"

    public var mudletValue: String {
        switch self {
        case .script: "script"
        case .always: "always"
        case .never: "never"
        }
    }
}

extension LogNameFormat: SettingChoice {}

/// The movement pad's designs, in the order the setting lists them.
public enum MovementPadDesign: String, SettingChoice {
    case current = "CURRENT"
    case thumb = "THUMB"
    case swipe = "SWIPE"
    case exits = "EXITS"
}

/// The script editor's designs, in the order the setting lists them.
public enum ScriptEditorDesign: String, SettingChoice {
    case current = "CURRENT"
    case workbench = "WORKBENCH"
    case onePage = "ONE_PAGE"
    case recipes = "RECIPES"

    /// The designs iOS has so far, which Settings and the library offer
    public static var offered: [ScriptEditorDesign] { [.current, .workbench, .onePage] }

    /// The design the library opens as: this one, or the current one for a design iOS has not got yet
    public var inUse: ScriptEditorDesign { Self.offered.contains(self) ? self : .current }
}

/// The edges of the screen, left and right whatever the language's direction, as a thumb is.
public enum MovementPadSide: String, SettingChoice {
    case left = "LEFT"
    case right = "RIGHT"
}
