// What the app knows of a profile's script windows, from IFrontend: Android's protocol ScriptWindows.kt, Gauge.kt,
// LabelLink.kt and PackageUi.kt. IFrontend.windows gives every window whole each time, so this is a value the game
// screen replaces, not one that follows a stream of changes as Android's does.

/// The kinds of ScriptWindowInfo.kind, upstream's enum names
public enum WindowKind {
    public static let miniConsole = "miniConsole"
    public static let userWindow = "userWindow"
    public static let label = "label"
    public static let commandLine = "commandLine"
    public static let textBox = "textBox"
    public static let scrollBox = "scrollBox"
    public static let mapper = "mapper"
    public static let mxpFrame = "mxpFrame"

    /// The kinds with a console of text, whose IFrontend.windowText they get
    public static let consoles: Set<String> = [miniConsole, userWindow, mxpFrame]
}

/// A window by its name and kind: names are unique within a kind only, and a console's command line shares its name
public struct WindowKey: Sendable, Hashable {
    public var name: String
    public var kind: String

    public init(_ name: String, _ kind: String) {
        self.name = name
        self.kind = kind
    }
}

extension ScriptWindowInfo {
    public var key: WindowKey { WindowKey(name, kind) }

    /// The window it is in; nil in the main window's area, a dock or an external frame
    public var parentKey: WindowKey? { parentKind.isEmpty ? nil : WindowKey(parent, parentKind) }

    /// The background as 0xAARRGGBB, its alpha the window's, or nil for none. A label's or a console's colour whose
    /// alpha is below 255 shows what is under it: Mudlet draws a console's over a transparent palette
    public var backgroundArgb: Int? {
        guard background >= ColorRun.rgbFlag else { return nil }
        return (background & 0xFF_FFFF) | (min(max(backgroundAlpha, 0), 255) << 24)
    }
}

/// A profile's script windows as IFrontend last gave them
public struct ScriptWindows: Sendable, Hashable {
    /// Parents before the windows they hold
    public var windows: [ScriptWindowInfo] {
        didSet { gauges = Gauge.of(windows) }
    }
    /// What each label shows and each text box holds, by name
    public var labels: [String: LabelInfo]
    public var textBoxes: [String: TextBoxInfo]
    public var mainArea: MainArea?
    /// Mudlet's character width in the main console, as the grids of mainArea bound it
    public var charWidth: CharWidth?

    public init(
        windows: [ScriptWindowInfo] = [], labels: [String: LabelInfo] = [:], textBoxes: [String: TextBoxInfo] = [:],
        mainArea: MainArea? = nil, charWidth: CharWidth? = nil
    ) {
        self.windows = windows
        gauges = Gauge.of(windows)
        self.labels = labels
        self.textBoxes = textBoxes
        self.mainArea = mainArea
        self.charWidth = charWidth
    }

    /// IFrontend.mainArea, which also narrows down Mudlet's character width
    public mutating func mainAreaChanged(_ area: MainArea) {
        mainArea = area
        charWidth = CharWidth.after(charWidth, area)
    }

    /// IFrontend.windows: everything whole, so what a window gone held goes with it
    public mutating func windowsChanged(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) {
        self.windows = windows
        self.labels = Dictionary(labels.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        self.textBoxes = Dictionary(textBoxes.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// The title on frame's tab, should it be a page of an MXP frame's tab header
    public func tabTitle(of frame: ScriptWindowInfo) -> String? {
        guard frame.kind == WindowKind.mxpFrame else { return nil }
        for window in windows {
            guard let tabs = window.frameTabs, let at = tabs.pages.firstIndex(of: frame.name) else { continue }
            return at < tabs.titles.count ? tabs.titles[at] : nil
        }
        return nil
    }

    /// The command line along the bottom of console, which shares its name, while it is shown
    public func commandLine(of console: ScriptWindowInfo) -> ScriptWindowInfo? {
        windows.first {
            $0.kind == WindowKind.commandLine && $0.shown && $0.parent == console.name && $0.parentKind == console.kind
        }
    }

    /// The Geyser gauges among the labels, by their back label's name: found as the windows change, not each time a
    /// label is drawn, which reads them
    public private(set) var gauges: [String: Gauge] = [:]
}

/// A Geyser gauge: the labels `<name>_back`, `<name>_front` and, if there, `<name>_text` in one parent. value is read
/// from the labels, the front's width against the back's, or its height in a vertical gauge, from 0 to 1: what a
/// screen reader is told when the back label has no accessible value, as for a gauge drawn by hand
public struct Gauge: Sendable, Hashable {
    public static let back = "_back"
    public static let front = "_front"
    public static let text = "_text"

    public var name: String
    public var back: ScriptWindowInfo
    public var front: ScriptWindowInfo
    public var text: ScriptWindowInfo?
    public var value: Double

    /// The value as a whole percentage, as a screen reader says it. Worked out in Float, as Android's is, and rounded
    /// as its Math.round(): 29 of 200 is 14.5 percent in Float, which rounds to 15, but 14.4999... in Double
    public var percent: Int { Int((Float(value) * 100 + 0.5).rounded(.down)) }

    /// The gauge's labels
    public var parts: Set<WindowKey> { Set([back.key, front.key] + (text.map { [$0.key] } ?? [])) }

    /// The gauges among windows, by their back label's name
    public static func of(_ windows: [ScriptWindowInfo]) -> [String: Gauge] {
        let labels = windows.filter { $0.kind == WindowKind.label }
        var gauges: [String: Gauge] = [:]
        for back in labels where back.name.hasSuffix(Self.back) && back.shown {
            let name = String(back.name.dropLast(Self.back.count))
            func sibling(_ suffix: String) -> ScriptWindowInfo? {
                labels.first { $0.name == name + suffix && $0.parent == back.parent && $0.parentKind == back.parentKind }
            }
            guard let front = sibling(Self.front) else { continue }
            gauges[back.name] = Gauge(name: name, back: back, front: front, text: sibling(Self.text), value: value(back, front))
        }
        return gauges
    }

    // A horizontal gauge's front is as high as its back, less the back's margins, and shorter across; a vertical
    // one's the other way round
    private static func value(_ back: ScriptWindowInfo, _ front: ScriptWindowInfo) -> Double {
        guard front.shown else { return 0 }
        let vertical = back.geometry.width - front.geometry.width < back.geometry.height - front.geometry.height
        let (part, whole) =
            vertical ? (front.geometry.height, back.geometry.height) : (front.geometry.width, back.geometry.width)
        return whole > 0 ? Double(min(max(Float(part) / Float(whole), 0), 1)) : 0
    }
}

/// Who follows a tapped link in a label's text: the engine, with IEngine.followLabelLink, as Mudlet's
/// TLabel::slot_linkActivated() does, but for a web link, which the app opens
public enum LabelLink: Sendable, Hashable {
    /// http: and https:, opened in the browser
    case web(String)
    /// Anything else, href as the label's text gives it
    case engine(String)

    public init(_ href: String) {
        let scheme = Self.scheme(href)
        self = scheme == "http" || scheme == "https" ? .web(Self.trimmed(href)) : .engine(href)
    }

    /// A prompt: link, whose text the engine puts on the input line, which then takes the focus
    public var prompts: Bool {
        if case .engine(let href) = self { Self.scheme(href) == "prompt" } else { false }
    }

    // A browser also drops the whitespace around an href before reading its scheme; Qt's whitespace
    // (QChar::isSpace), which is Unicode's without U+001C to U+001F
    private static func trimmed(_ link: String) -> String {
        func space(_ c: Unicode.Scalar) -> Bool {
            !(0x1C...0x1F).contains(c.value) && (c.properties.isWhitespace || c.value == 0x85)
        }
        let scalars = link.unicodeScalars
        guard let first = scalars.firstIndex(where: { !space($0) }), let last = scalars.lastIndex(where: { !space($0) })
        else { return "" }
        return String(scalars[first...last])
    }

    /// The scheme as TLabelModel::followLink() reads it: before the first colon of the trimmed href, in lower case,
    /// only where something comes before that colon
    private static func scheme(_ link: String) -> String? {
        let href = trimmed(link)
        guard let colon = href.firstIndex(of: ":"), colon > href.startIndex else { return nil }
        return href[..<colon].lowercased()
    }
}

/// The width of a character of Mudlet's main console in its pixels: more than low and at most high. A grid of columns
/// in a text area textW wide says it is in (textW / (columns + 1), textW / columns], and each mainArea narrows that
/// down, until one that does not fit says the font changed
public struct CharWidth: Sendable, Hashable {
    public var low: Double
    public var high: Double

    public init(_ low: Double, _ high: Double) {
        self.low = low
        self.high = high
    }

    public var estimate: Double { (low + high) / 2 }

    // Mudlet never makes the grid narrower than this, so a grid at the floor says nothing of the font
    static let minColumns = 40

    public static func after(_ known: CharWidth?, _ area: MainArea) -> CharWidth? {
        let columns = area.grid.width
        let textW = Double(area.textRect.width)
        guard columns > minColumns, textW > 0 else { return known }
        let sample = CharWidth(textW / Double(columns + 1), textW / Double(columns))
        guard let known else { return sample }
        let low = max(known.low, sample.low)
        let high = min(known.high, sample.high)
        return low < high ? CharWidth(low, high) : sample
    }
}
