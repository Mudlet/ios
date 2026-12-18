import Foundation
import Synchronization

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
}

/// A window by its name and kind, which together name it: a label and a console may share a name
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

    /// The window it is in, or nil for the main window's area, a dock or an external MXP frame
    public var parentKey: WindowKey? { parentKind.isEmpty ? nil : WindowKey(parent, parentKind) }

    /// background with backgroundAlpha as its alpha, or nil for a window without one. A label's or a console's colour
    /// whose alpha is below 255 shows what is under it: Mudlet draws a console's over a transparent palette.
    public var backgroundColor: ConsoleColor? {
        guard background >= ColorRun.rgbFlag else { return nil }
        return ConsoleColor(rgb: background & 0xFFFFFF, alpha: Double(min(max(backgroundAlpha, 0), 255)) / 255)
    }
}

/// What the UI knows of a profile's script windows, from what the engine tells the app's IFrontend. Immutable: the app
/// holds it as one piece of state, replaced by the after methods, each named for the IFrontend call it follows.
public struct ScriptWindows: Sendable, Hashable {
    /// In the order the engine gave them: parents before the windows they hold
    public internal(set) var windows: [ScriptWindowInfo] = []
    /// The rows the engine last pushed for each console, by its name
    public internal(set) var text: [String: WindowText] = [:]
    public internal(set) var mainArea: MainArea?
    /// Mudlet's character width in the main console, as the grids of mainArea bound it
    public internal(set) var charWidth: CharWidth?
    /// What scripts set the windows' command lines to, by name, until the UI shows it and calls commandLineShown
    public internal(set) var commandLines: [String: String] = [:]
    /// What each label shows, by its name
    public internal(set) var labels: [String: LabelInfo] = [:]
    /// What each text box holds, by its name: as the engine last gave it, or as the player has since typed it
    /// (textBoxTyped)
    public internal(set) var textBoxes: [String: TextBoxInfo] = [:]
    /// A number for each text box that changes each time a script changes its text, by its name, which a box drawn
    /// takes as a script's text to show: the player's own text, kept by textBoxTyped, never changes it
    public internal(set) var textBoxEdits: [String: Int64] = [:]
    /// What IEngine.link last said of each console's links, by the console's name and the link's id: of those its text
    /// still has, kept until the app reads them again, as new text may have changed them
    public internal(set) var links: [String: [Int: ConsoleLink]] = [:]

    /// The kinds with a console of text: windowText is theirs
    public static let consoleKinds: Set<String> = [WindowKind.miniConsole, WindowKind.userWindow, WindowKind.mxpFrame]

    // Across states and engine instances, and from the clock, so that a box's saved edit is not another's after a restart
    private static let nextEdit = Atomic<Int64>(Int64(Date().timeIntervalSince1970 * 1000))

    public init() {}

    /// IFrontend.windows: every window, and what each label shows and text box holds, whole. The text, links, labels and
    /// text boxes of windows no longer there go.
    public func afterWindows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) -> ScriptWindows {
        let consoles = Set(windows.filter { $0.console != nil }.map(\.name))
        var state = self
        state.windows = windows
        state.text = text.filter { consoles.contains($0.key) }
        state.links = links.filter { consoles.contains($0.key) }
        state.labels = Dictionary(labels.map { ($0.name, $0) }, uniquingKeysWith: { _, last in last })
        state.textBoxes = [:]
        state.textBoxEdits = [:]
        for box in textBoxes {
            let edit = self.textBoxes[box.name]?.text == box.text ? textBoxEdits[box.name] : nil
            state.textBoxes[box.name] = box
            state.textBoxEdits[box.name] = edit ?? Self.newEdit()
        }
        return state
    }

    /// IFrontend.windowText: a console's latest rows. A link that has left them goes; the others wait for what the
    /// engine says of them now.
    public func afterWindowText(_ window: String, _ rows: WindowText) -> ScriptWindows {
        var state = self
        state.text[window] = rows
        if let old = links[window] {
            let shown = Set(rows.rows.flatMap { row in Self.linkIds(row) })
            let kept = old.filter { shown.contains($0.key) }
            state.links[window] = kept.isEmpty ? nil : kept
        }
        return state
    }

    /// IFrontend.mainArea
    public func afterMainArea(_ area: MainArea) -> ScriptWindows {
        var state = self
        state.mainArea = area
        state.charWidth = CharWidth.after(charWidth, area)
        return state
    }

    /// IFrontend.windowCommandLine
    public func afterWindowCommandLine(_ name: String, text: String) -> ScriptWindows {
        var state = self
        state.commandLines[name] = text
        return state
    }

    /// What IEngine.link(window:id:) gave for a link of the console window. The main console's links are not a script
    /// window's, and a console with no text has none to ask about.
    public func afterLink(_ window: String, id: Int, _ link: ConsoleLink) -> ScriptWindows {
        guard text[window] != nil else { return self }
        var state = self
        state.links[window, default: [:]][id] = link
        return state
    }

    public func commandLineShown(_ name: String) -> ScriptWindows {
        var state = self
        state.commandLines[name] = nil
        return state
    }

    /// The player typed typed in the text box name, and IEngine.setTextBoxText answered that the box holds held: kept
    /// here, as the engine gives it back only with the next windows. Held text that is not what the player typed is a
    /// change the box shows, as a script's is.
    public func textBoxTyped(_ name: String, typed: String, held: String) -> ScriptWindows {
        guard var box = textBoxes[name] else { return self }
        box.text = held
        var state = self
        state.textBoxes[name] = box
        if held != typed { state.textBoxEdits[name] = Self.newEdit() }
        return state
    }

    /// The Geyser gauges among the labels, by their back label's name
    public var gauges: [String: Gauge] { Gauge.of(windows) }

    /// The gauge each label of one is part of, by the label's key
    public var gaugeParts: [WindowKey: Gauge] {
        var parts: [WindowKey: Gauge] = [:]
        for gauge in gauges.values {
            for part in gauge.parts { parts[part] = gauge }
        }
        return parts
    }

    /// The title on frame's tab, should it be a page of an MXP frame's tab header (ScriptWindowInfo.frameTabs)
    public func tabTitleOf(_ frame: ScriptWindowInfo) -> String? {
        guard frame.kind == WindowKind.mxpFrame else { return nil }
        for window in windows {
            guard let tabs = window.frameTabs, let i = tabs.pages.firstIndex(of: frame.name), i < tabs.titles.count else { continue }
            return tabs.titles[i]
        }
        return nil
    }

    /// The command line along the bottom of console, which shares its name, while it is shown
    public func commandLineOf(_ console: ScriptWindowInfo) -> ScriptWindowInfo? {
        windows.first { $0.kind == WindowKind.commandLine && $0.shown && $0.parent == console.name && $0.parentKind == console.kind }
    }

    private static func newEdit() -> Int64 {
        nextEdit.add(1, ordering: .relaxed).newValue
    }

    // A run past the row's end is cut to it, and one cut to nothing holds no link
    private static func linkIds(_ row: WindowText.Row) -> [Int] {
        let length = row.text.utf16.count
        return row.runs.compactMap { run in
            let start = min(max(run.start, 0), length)
            let end = min(max(run.start + run.length, start), length)
            return run.link > 0 && end > start ? run.link : nil
        }
    }
}

/// The width of a character of Mudlet's main console in its pixels: more than low and at most high. A grid of
/// `columns` in a text area `textW` wide says it is in `(textW / (columns + 1), textW / columns]`, and each mainArea
/// narrows that down, until one that does not fit says the font changed.
public struct CharWidth: Sendable, Hashable {
    public let low: Double
    public let high: Double

    public init(_ low: Double, _ high: Double) {
        precondition(low < high, "an empty interval: (\(low), \(high)]")
        self.low = low
        self.high = high
    }

    public var estimate: Double { (low + high) / 2 }

    // Mudlet never makes the grid narrower than this, so a grid at the floor says nothing of the font
    public static let minColumns = 40

    public static func after(_ known: CharWidth?, _ area: MainArea) -> CharWidth? {
        let columns = area.grid.width
        let textW = Double(area.textRect.width)
        if columns <= minColumns || textW <= 0 { return known }
        let sample = CharWidth(textW / Double(columns + 1), textW / Double(columns))
        guard let known else { return sample }
        let low = max(known.low, sample.low)
        let high = min(known.high, sample.high)
        return low < high ? CharWidth(low, high) : sample
    }
}
