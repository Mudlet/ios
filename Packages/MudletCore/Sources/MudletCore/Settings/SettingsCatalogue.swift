/// Whose values a settings page reads to show it: the app's, or one open game's.
@MainActor
public protocol SettingsValues: AnyObject {
    func value<Value>(_ setting: Setting<Value>) -> Value
}

extension AppSettings: SettingsValues {
    public func value<Value>(_ setting: Setting<Value>) -> Value { self[setting] }
}

extension ProfileSettings: SettingsValues {}

/// A page of the settings, as Android's `SettingsCategory`: `forGame` ones hold each game's own settings, the others
/// the app's. Those `sharedByGames` Mudlet keeps for every profile at once, so "New games" lacks them. In the order
/// the settings screen lists them.
public enum SettingsPage: String, CaseIterable, Sendable, Identifiable {
    case display
    case colours
    case map
    case accessibility
    case input
    case connection
    case sound
    case security
    case logging
    case advanced
    case appearance
    case screenReader
    case notifications

    public var id: String { rawValue }

    public var forGame: Bool {
        switch self {
        case .appearance, .screenReader, .notifications: false
        default: true
        }
    }

    public var sharedByGames: Bool { self == .sound }

    /// The pages of one open game's settings.
    public static let gamePages = allCases.filter(\.forGame)

    /// The pages of what each game added in the app starts with.
    public static let newGamePages = allCases.filter { $0.forGame && !$0.sharedByGames }

    /// The pages of the app's own settings, the same for every game.
    public static let appPages = allCases.filter { !$0.forGame }

    /// This page's rows: a game's page, `inGame`, has the `gameOnly` ones too.
    public func rows(inGame: Bool) -> [SettingsRow] {
        SettingsCatalogue.rows.filter { $0.page == self && (inGame || !$0.gameOnly) }
    }
}

/// One row of a settings page, as Android's `SettingEntry`. `id` names it on its page and in search: its setting's key,
/// or an action's. It shows only while `shownWhen` holds, if it has one.
public struct SettingsRow: Sendable, Identifiable {
    public enum Kind: Sendable {
        /// A switch.
        case toggle(Setting<Bool>)
        /// One of a few options.
        case choice(any ChoiceSetting)
        /// A whole number on a slider, with buttons a step either way.
        case number(Setting<Int>, NumberSlider)
        /// A whole number typed in, as desktop Mudlet's spin boxes, for a range too long for a slider; one outside
        /// `range` is not kept.
        case typedNumber(Setting<Int>, range: ClosedRange<Int>)
        /// Some text typed in, kept as the field is left or submitted.
        case typedText(Setting<String>, TypedText)
        /// A colour, 0xRRGGBB.
        case colour(Setting<Int>)
        /// One of many `choices`, such as Mudlet's names for something, from a list.
        case pick(Setting<String>, choices: [String])
        /// Something done to an open game at once.
        case action(SettingsAction)
        /// The app's language, which iOS keeps for each app itself, as Android 13 and later do: no setting of the app's.
        case appLanguage
        /// The font of the game's text, from a list that fonts of the player's own are added to.
        case font(Setting<String>)
    }

    public let page: SettingsPage
    public let kind: Kind
    /// Whether only a game's page has it, not "New games".
    public let gameOnly: Bool
    /// Whether it says under its label that it is experimental.
    public let experimental: Bool
    public let shownWhen: SettingsCondition?

    init(
        _ page: SettingsPage, _ kind: Kind, gameOnly: Bool = false, experimental: Bool = false,
        shownWhen: SettingsCondition? = nil
    ) {
        self.page = page
        self.kind = kind
        // An action needs a game to act on
        if case .action = kind {
            self.gameOnly = true
        } else {
            self.gameOnly = gameOnly
        }
        self.experimental = experimental
        self.shownWhen = shownWhen
    }

    public var id: String {
        switch kind {
        case let .action(action): return action.rawValue
        case .appLanguage: return "appLanguage"
        case .toggle, .choice, .number, .typedNumber, .typedText, .colour, .pick, .font: return setting?.key ?? ""
        }
    }

    /// The setting it changes; none for an action or the app's language.
    public var setting: (any AnySetting)? {
        switch kind {
        case let .toggle(setting): setting
        case let .choice(setting): setting
        case let .number(setting, _): setting
        case let .typedNumber(setting, _): setting
        case let .typedText(setting, _): setting
        case let .colour(setting): setting
        case let .pick(setting, _): setting
        case let .font(setting): setting
        case .action, .appLanguage: nil
        }
    }

    /// Whether it shows with these values of the others: some mean nothing until another asks for them.
    @MainActor
    public func isShown(with values: any SettingsValues) -> Bool {
        shownWhen?.holds(in: values) ?? true
    }
}

/// A whole number's slider: `step` is what its buttons change it by, to the next multiple; `heldAtMostBy` a switch
/// that, while on, holds it at the range's most, as desktop Mudlet's "Use maximum lines possible"; `showsSample` a
/// line of game text at its size.
public struct NumberSlider: Sendable {
    public let range: ClosedRange<Int>
    public let step: Int
    public let heldAtMostBy: Setting<Bool>?
    public let showsSample: Bool

    init(_ range: ClosedRange<Int>, step: Int = 1, heldAtMostBy: Setting<Bool>? = nil, showsSample: Bool = false) {
        self.range = range
        self.step = step
        self.heldAtMostBy = heldAtMostBy
        self.showsSample = showsSample
    }

    /// The value a step below `value`, at the multiple of `step` under it, within the range.
    public func less(than value: Int) -> Int {
        min(max((value - 1) / step * step, range.lowerBound), range.upperBound)
    }

    /// The value a step above `value`, at the multiple of `step` over it, within the range.
    public func more(than value: Int) -> Int {
        min(max((value / step + 1) * step, range.lowerBound), range.upperBound)
    }
}

/// What a typed text row checks and shows besides the text.
public enum TypedText: Sendable {
    case plain
    /// A log's name: refused with a path separator, shown with the extension its format gives it.
    case logFileName
}

/// When a row shows.
public enum SettingsCondition: Sendable {
    case isOn(Setting<Bool>)
    case logNameFormatIs(LogNameFormat)

    @MainActor
    public func holds(in values: any SettingsValues) -> Bool {
        switch self {
        case let .isOn(setting): values.value(setting)
        case let .logNameFormatIs(format): values.value(AppSetting.logNameFormat) == format
        }
    }
}

/// What an action row does; the raw value is Android's key for it.
public enum SettingsAction: String, Sendable, CaseIterable {
    /// Sets the game's four borders back to none.
    case clearBorders
    /// Desktop Mudlet's "Clear stored media".
    case clearStoredMedia
}

/// A setting of a few options, whatever their type, so a row can hold one: a view opens it to its `Setting`.
public protocol ChoiceSetting: AnySetting {
    associatedtype Choice: SettingChoice
    var choiceSetting: Setting<Choice> { get }
}

extension Setting: ChoiceSetting where Value: SettingChoice {
    public var choiceSetting: Setting<Value> { self }
}

extension ChoiceSetting {
    /// The raw values of the options a player is offered, in their order.
    public var choiceValues: [String] { Choice.allCases.map(\.rawValue) }
}

/// Every row of the settings screen, in the order its pages show them, as Android's `settingsCatalogue`. A game page's
/// rows are each game's own settings, and actions. Android's rows that iOS has not: the app's language, which iOS
/// sets in its own Settings app, the wallpaper colours and the test builds. Android's Experimental page has no page of
/// its own: the movement pad's design and side are on Appearance under the pad's switches, and the script editor's
/// design last there.
public enum SettingsCatalogue {
    /// The names Mudlet reads a game's text in, as Lua's `getServerEncodingsList()` gives them and in its order, which
    /// is desktop Mudlet's preferences'.
    public static let serverEncodings = [
        "ASCII", "UTF-8", "EUC-KR", "SHIFT_JIS", "EUC-JP", "GBK", "GB18030", "BIG5", "BIG5-HKSCS", "ISO 8859-1",
        "CP1162", "CP437", "CP667", "CP737", "CP850", "CP866", "CP869", "ISO 8859-10", "ISO 8859-11", "ISO 8859-13",
        "ISO 8859-14", "ISO 8859-15", "ISO 8859-16", "ISO 8859-2", "ISO 8859-3", "ISO 8859-4", "ISO 8859-5",
        "ISO 8859-6", "ISO 8859-7", "ISO 8859-8", "ISO 8859-9", "KOI8-R", "KOI8-U", "MACINTOSH", "MEDIEVIA",
        "WINDOWS-1250", "WINDOWS-1251", "WINDOWS-1252", "WINDOWS-1253", "WINDOWS-1254", "WINDOWS-1255",
        "WINDOWS-1256", "WINDOWS-1257", "WINDOWS-1258",
    ]

    /// The settings no page has, with why: none of Mudlet's, and of the app's its own record of a question asked.
    public static let leftOut: [any AnySetting] = [AppSetting.screenReaderOffered]

    public static let rows: [SettingsRow] =
        display + colours + map + accessibility + input + connection + sound
        + advanced + security + logging + appearance + screenReader + notifications

    public static func row(_ id: String) -> SettingsRow? { rows.first { $0.id == id } }

    private static let display: [SettingsRow] =
        [
            SettingsRow(
                .display,
                .number(
                    AppSetting.consoleBufferSize,
                    NumberSlider(
                        100...AppSetting.mostLines, step: 1000, heldAtMostBy: AppSetting.useMaxConsoleBufferSize))),
            SettingsRow(.display, .toggle(AppSetting.useMaxConsoleBufferSize)),
            SettingsRow(.display, .toggle(AppSetting.gameLinks)),
            SettingsRow(.display, .toggle(AppSetting.alertOnNewData)),
        ]
        + AppSetting.borders.map {
            SettingsRow(.display, .typedNumber($0, range: -1_000_000...1_000_000), gameOnly: true)
        }
        + [
            SettingsRow(.display, .action(.clearBorders)),
            // Experimental, so last on its page; the width is read only while the switch is on, as on desktop Mudlet
            SettingsRow(.display, .toggle(AppSetting.undoWrap), experimental: true),
            SettingsRow(
                .display, .number(AppSetting.undoWrapWidth, NumberSlider(20...500)),
                shownWhen: .isOn(AppSetting.undoWrap)),
        ]

    private static let colours: [SettingsRow] =
        [SettingsRow(.colours, .toggle(AppSetting.gameChangesColours))]
        + AppSetting.colours.map { SettingsRow(.colours, .colour($0)) }

    private static let map: [SettingsRow] =
        [
            SettingsRow(.map, .number(AppSetting.mapRoomSize, NumberSlider(1...11))),
            SettingsRow(.map, .number(AppSetting.mapExitSize, NumberSlider(1...11))),
            SettingsRow(.map, .toggle(AppSetting.mapRoomBorders)),
            SettingsRow(.map, .number(AppSetting.mapRoomBorderSize, NumberSlider(1...11))),
            SettingsRow(.map, .toggle(AppSetting.mapLargeAreaExitArrows)),
            SettingsRow(.map, .choice(AppSetting.playerRoomStyle)),
            SettingsRow(.map, .number(AppSetting.playerRoomOuterDiameter, NumberSlider(50...200))),
            SettingsRow(.map, .number(AppSetting.playerRoomInnerDiameter, NumberSlider(0...96))),
            SettingsRow(.map, .colour(AppSetting.playerRoomOuterColour)),
            SettingsRow(.map, .colour(AppSetting.playerRoomInnerColour)),
        ] + AppSetting.mapColours.map { SettingsRow(.map, .colour($0)) }

    private static let accessibility: [SettingsRow] = [
        SettingsRow(.accessibility, .toggle(AppSetting.readNewText)),
        SettingsRow(.accessibility, .toggle(AppSetting.advertiseScreenReader)),
        SettingsRow(.accessibility, .choice(AppSetting.blankLines)),
        SettingsRow(.accessibility, .choice(AppSetting.caretKey)),
        SettingsRow(.accessibility, .toggle(AppSetting.closedCaptions)),
        SettingsRow(.accessibility, .toggle(AppSetting.blinkText)),
    ]

    private static let input: [SettingsRow] = [
        SettingsRow(.input, .choice(AppSetting.showSentText)),
        SettingsRow(.input, .toggle(AppSetting.unixLineEndings)),
        SettingsRow(.input, .toggle(AppSetting.clearInputAfterSend)),
        SettingsRow(.input, .typedText(AppSetting.commandSeparator, .plain)),
        SettingsRow(.input, .toggle(AppSetting.highlightHistory)),
        SettingsRow(.input, .toggle(AppSetting.showPasswords)),
        SettingsRow(.input, .toggle(AppSetting.runAllKeyBindings)),
    ]

    private static let connection: [SettingsRow] =
        [
            SettingsRow(.connection, .pick(AppSetting.serverEncoding, choices: serverEncodings)),
            SettingsRow(.connection, .toggle(AppSetting.offerSecureConnection)),
        ]
        + [
            AppSetting.gmcp, AppSetting.msdp, AppSetting.mssp, AppSetting.msp, AppSetting.mxp, AppSetting.mtts,
            AppSetting.mnes, AppSetting.naws, AppSetting.charset, AppSetting.newEnviron,
        ].map { SettingsRow(.connection, .toggle($0)) }

    private static let sound: [SettingsRow] = [
        SettingsRow(.sound, .toggle(AppSetting.muteScripts)),
        SettingsRow(.sound, .toggle(AppSetting.muteGame)),
    ]

    private static let advanced: [SettingsRow] = [
        AppSetting.forceCompressionOff, AppSetting.forceGaOff, AppSetting.fixLinebreaks,
        AppSetting.versionInTerminalType, AppSetting.forceMxpOn, AppSetting.lazyTriggerVariables,
        AppSetting.showScriptErrors,
    ].map { SettingsRow(.advanced, .toggle($0)) }

    private static let security: [SettingsRow] =
        [
            AppSetting.gameInstallsPackages, AppSetting.gamePlaysMedia, AppSetting.acceptExpiredCertificate,
            AppSetting.acceptSelfSignedCertificate, AppSetting.acceptAnyCertificate,
        ].map { SettingsRow(.security, .toggle($0)) }
        + [SettingsRow(.security, .action(.clearStoredMedia))]

    private static let logging: [SettingsRow] = [
        SettingsRow(.logging, .toggle(AppSetting.logInHtml)),
        SettingsRow(.logging, .toggle(AppSetting.logTimestamps)),
        SettingsRow(.logging, .choice(AppSetting.logNameFormat)),
        // As desktop's "Log name:", only for a named file
        SettingsRow(
            .logging, .typedText(AppSetting.logFileName, .logFileName), shownWhen: .logNameFormatIs(.named)),
    ]

    private static let appearance: [SettingsRow] = [
        SettingsRow(.appearance, .appLanguage),
        SettingsRow(.appearance, .number(AppSetting.textSize, NumberSlider(6...32, showsSample: true))),
        SettingsRow(.appearance, .font(AppSetting.consoleFont)),
        SettingsRow(.appearance, .toggle(AppSetting.movementPad)),
        SettingsRow(.appearance, .toggle(AppSetting.movementPadOverText)),
        SettingsRow(.appearance, .choice(AppSetting.movementPadDesign)),
        SettingsRow(.appearance, .choice(AppSetting.movementPadSide)),
        SettingsRow(.appearance, .toggle(AppSetting.mapBehindText)),
        SettingsRow(.appearance, .toggle(AppSetting.mapInCorner)),
        SettingsRow(.appearance, .toggle(AppSetting.mapBesideText)),
        SettingsRow(.appearance, .choice(AppSetting.scriptEditorDesign), experimental: true),
    ]

    private static let screenReader: [SettingsRow] = [
        SettingsRow(.screenReader, .toggle(AppSetting.scriptSpeechThroughScreenReader))
    ]

    private static let notifications: [SettingsRow] = [
        SettingsRow(.notifications, .toggle(AppSetting.gameTextInNotifications))
    ]
}
