import Foundation

// The script library's rules apart from its screens: Android's ui/scripts/ScriptTree.kt.

extension ScriptItemInfo {
    /// Whether the library goes into this item on a tap, and opens its page from there: a folder, or an item with
    /// children in it, as a trigger that others chain from and a timer with offset timers
    public func holdsItems(children: Int) -> Bool { folder || children > 0 }

    /// The one thing most worth saying of this item, which has children items directly in it; nil for one that just
    /// runs
    public func rowStatus(children: Int) -> RowStatus? {
        if !error.isEmpty { return .notRunning(error) }
        if folder { return .holds(children) }
        if !enabled { return .off }
        if !active { return .idle }
        if children > 0 { return .holds(children) }
        if !package.isEmpty { return .fromPackage(package) }
        return nil
    }

    /// The folder a package or module's items came in, at the top level: the items in it have its package too
    var isPackageFolder: Bool { folder && parent == 0 && !package.isEmpty }
}

/// What an item's row says under its name and summary
public enum RowStatus: Sendable, Hashable {
    /// Why it cannot run, in English as Mudlet gives it
    case notRunning(String)
    case holds(Int)
    case off
    /// Switched on, but in a folder that is off, or new and never applied
    case idle
    case fromPackage(String)
}

/// What the library offers to add where it is
public enum ScriptAdds: Sendable, Hashable {
    case itemAndFolder
    /// At the buttons' top level and in a package's folder, where a folder is a toolbar and a button outside one is
    /// never drawn
    case toolbar
    /// Inside an item that is not a folder: Mudlet's add takes only a folder to add to
    case nothing

    /// What can be added to parent, nil for the top level, among the items of kind
    public init(kind: ScriptItemKind, parent: ScriptItemInfo?) {
        if let parent, !parent.folder {
            self = .nothing
        } else if kind == .button && (parent?.isPackageFolder ?? true) {
            self = .toolbar
        } else {
            self = .itemAndFolder
        }
    }
}

extension [ScriptItemInfo] {
    /// The items in the folder parent (0 for the top level), in the order the engine listed them
    public func children(of parent: Int) -> [ScriptItemInfo] { filter { $0.parent == parent } }

    /// These, kind's items, without those of hidden (deleted, with their Undo offered) and what is in them
    public func withoutHidden(_ kind: ScriptItemKind, _ hidden: [ScriptItemKey]) -> [ScriptItemInfo] {
        var gone = Set(hidden.filter { $0.kind == kind }.map(\.id))
        if gone.isEmpty { return self }
        // Depth first, so each folder comes before what is in it
        return filter { item in
            let inGone = gone.contains(item.id) || gone.contains(item.parent)
            if inGone { gone.insert(item.id) }
            return !inGone
        }
    }

    /// The folders from the top level down to folder, folder last; empty for the top level or a folder not listed
    public func path(to folder: Int) -> [ScriptItemInfo] {
        let byId = Dictionary(map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var path: [ScriptItemInfo] = []
        var at = byId[folder]
        // A parent's id names a listed folder, but a loop would never end, so each is visited once
        while let item = at, !path.contains(where: { $0.id == item.id }) {
            path.append(item)
            at = byId[item.parent]
        }
        return path.reversed()
    }

    /// Whether item, one of these, is the folder a package or module's items came in, wherever it was moved since: the
    /// items in it have its package too, but the folder it was moved into does not
    public func isPackageFolder(_ item: ScriptItemInfo) -> Bool {
        if item.isPackageFolder { return true }
        guard item.folder, !item.package.isEmpty, let parent = first(where: { $0.id == item.parent }) else {
            return false
        }
        return parent.package != item.package
    }

    /// The folders item can be moved into among these, kind's items as listed, in their order: nil first for the top
    /// level. Not the folder it is in, nor itself or a folder inside it, as Mudlet refuses those; where ScriptAdds
    /// takes only toolbars, only a folder; and none for a module's own folder, which Mudlet keeps where it is. Only
    /// folders take it, though the desktop editor also drops a trigger on another to chain it.
    public func moveTargets(_ kind: ScriptItemKind, item: ScriptItemInfo) -> [ScriptItemInfo?] {
        if item.pinned { return [] }
        var inside: Set<Int> = [item.id]
        // Depth first, so each folder comes before what is in it
        for node in self where inside.contains(node.parent) { inside.insert(node.id) }
        let targets: [ScriptItemInfo?] = [nil] + filter(\.folder)
        return targets.filter { target in
            let id = target?.id ?? 0
            guard id != item.parent, !inside.contains(id) else { return false }
            switch ScriptAdds(kind: kind, parent: target) {
            case .itemAndFolder: return true
            case .toolbar: return item.folder
            case .nothing: return false
            }
        }
    }

    /// What keeps item, one of these, from being moved everywhere; nil for nothing
    public func stays(_ item: ScriptItemInfo) -> ScriptStays? {
        if item.pinned { return .module }
        if item.parent != 0, first(where: { $0.id == item.parent })?.folder != true { return .insideItem }
        return nil
    }

    /// Whether item, one of these, is a module's folder or in one: Mudlet writes what changes there to the module's
    /// file alone, and only for a module that is synced, so for any other it is gone when the profile is next opened
    public func inModule(_ item: ScriptItemInfo) -> Bool { path(to: item.id).first?.pinned == true }

    /// The position IEngine.moveScriptItem takes to put item before the item over it, or for not up after the one under
    /// it; nil where there is none, or where it stays. These are all the engine lists, as it counts them, and shown
    /// those the player sees, without the ones deleted with their Undo still offered, which are stepped over; so is a
    /// module's folder, as Mudlet loads the modules after the profile's own items each time, whatever their order was.
    /// With alike a folder steps over folders and an item over items, for a page that lists the two apart.
    public func stepPosition(
        _ item: ScriptItemInfo, up: Bool, shown: [ScriptItemInfo], alike: Bool = false
    ) -> Int? {
        guard stays(item) == nil else { return nil }
        let siblings = children(of: item.parent)
        guard let at = siblings.firstIndex(where: { $0.id == item.id }) else { return nil }
        let seen = Set(
            shown.children(of: item.parent).filter { !$0.pinned && (!alike || $0.folder == item.folder) }.map(\.id))
        // The engine counts the position with the item taken out, so past the one there now is at its index either way
        return up
            ? siblings[..<at].lastIndex { seen.contains($0.id) }
            : siblings[(at + 1)...].firstIndex { seen.contains($0.id) }
    }

    /// What node is among these, the buttons as listed. Until its folder is listed, a folder inside another is taken
    /// for a menu. As listed, where it is: a page open since before a move of its folder has the package it had then.
    public func buttonPart(_ node: ScriptItemInfo) -> ButtonPart {
        let node = first { $0.id == node.id } ?? node
        if !node.folder { return .button }
        if isPackageFolder(node) { return .package }
        if node.parent == 0 || first(where: { $0.id == node.parent })?.isPackageFolder == true { return .toolbar }
        return .menu
    }
}

/// Why an item cannot be moved everywhere
public enum ScriptStays: Sendable, Hashable {
    /// The folder a module's items came in: Mudlet refuses every move of it
    case module
    /// In an item that is not a folder, as a trigger another chains from: the engine puts nothing in one, so it can
    /// only leave
    case insideItem
}

/// What an item of the buttons is, as the desktop editor tells them apart, each with fields of its own
public enum ButtonPart: Sendable, Hashable {
    /// The folder a package or module's buttons came in, which Mudlet keeps as the package made it
    case package
    /// A folder at the top level or in a package's folder: it has a place, a direction and columns
    case toolbar
    /// A folder in a toolbar, which opens as a menu of what is in it
    case menu
    case button
}

/// The engine's search options, the desktop editor's: only text in the case typed, and only whole words
public struct ScriptSearchOptions: Sendable, Hashable {
    public var caseSensitive: Bool
    public var wholeWord: Bool

    public init(caseSensitive: Bool = false, wholeWord: Bool = false) {
        self.caseSensitive = caseSensitive
        self.wholeWord = wholeWord
    }
}

/// An item a search found, with the folders it is in, the outermost first, and the places the engine's search found
/// the text in it, in its order, but for its name, which its row shows
public struct ScriptSearchResult: Sendable, Hashable {
    public var kind: ScriptItemKind
    public var item: ScriptItemInfo
    public var folders: [ScriptItemInfo]
    public var places: [ScriptSearchMatch]
    public var key: ScriptItemKey { ScriptItemKey(kind, item.id) }

    public init(kind: ScriptItemKind, item: ScriptItemInfo, folders: [ScriptItemInfo], places: [ScriptSearchMatch] = [])
    {
        self.kind = kind
        self.item = item
        self.folders = folders
        self.places = places
    }
}

extension ScriptSearchMatch {
    /// Its text without its indent, and the part of it that length UTF-16 units of a query match, with what is before
    /// and after that: only the end of what is before a match far along the text, for a row that shows its first lines
    public func parts(length: Int) -> (before: String, found: String, after: String) {
        let units = Array(text.utf16)
        let from = min(max(start, 0), units.count)
        let to = min(from + max(length, 0), units.count)
        let indent = min(text.prefix { $0.isWhitespace }.utf16.count, from)
        func string(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        var before = string(indent..<from)
        if before.count > 20 { before = "…" + before.suffix(12) }
        return (before, string(from..<to), string(to..<units.count))
    }
}

/// The engine's answer to a search, with what it was asked
public struct ScriptSearchAnswer: Sendable, Hashable {
    public var text: String
    public var options: ScriptSearchOptions
    public var search: ScriptSearch

    public init(text: String, options: ScriptSearchOptions, search: ScriptSearch) {
        self.text = text
        self.options = options
        self.search = search
    }

    /// Whether it is of a search of query by options, and stopped at the limit
    public func stoppedShort(of query: String, options: ScriptSearchOptions) -> Bool {
        text == query && self.options == options && search.more
    }
}

/// The items of every kind, in each kind's order, that the engine's search found query in, by options, with where:
/// found, once it answers that search; and with neither option, also those whose name or summary (its patterns, time,
/// key or command) has each word of query, which needs no engine and finds a timer by its time and a key by its name
public func searchScripts(
    _ query: String, lists: [ScriptItemKind: [ScriptItemInfo]], options: ScriptSearchOptions = .init(),
    found: ScriptSearchAnswer? = nil
) -> [ScriptSearchResult] {
    let answers = found.flatMap { $0.text == query && $0.options == options ? $0.search.matches : nil } ?? []
    let places = Dictionary(grouping: answers) { ScriptItemKey($0.kind, $0.item) }
    return ScriptItemKind.allCases.flatMap { kind -> [ScriptSearchResult] in
        let items = lists[kind] ?? []
        return items.compactMap { item in
            let at = places[ScriptItemKey(kind, item.id)]
            let named = options == ScriptSearchOptions() && searchMatches(query, [item.name, item.summary])
            guard at != nil || named else { return nil }
            return ScriptSearchResult(
                kind: kind, item: item, folders: items.path(to: item.parent),
                places: (at ?? []).filter { $0.field != .name })
        }
    }
}

/// Whether each word of query is part of one of texts, whatever their case and accents; a query of no words matches
/// nothing
public func searchMatches(_ query: String, _ texts: [String]) -> Bool {
    func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
    let words = fold(query).split(whereSeparator: \.isWhitespace)
    if words.isEmpty { return false }
    let folded = texts.map(fold)
    return words.allSatisfy { word in folded.contains { $0.contains(word) } }
}

extension [TriggerPattern] {
    /// These with the one at from moved to to; as they were if either is out of range
    public func moved(from: Int, to: Int) -> [TriggerPattern] {
        guard indices.contains(from), indices.contains(to) else { return self }
        var patterns = self
        patterns.insert(patterns.remove(at: from), at: to)
        return patterns
    }
}

extension TriggerPattern {
    /// A pattern of type with nothing in it yet, but a spacer's one line
    public static func new(_ type: TriggerPatternType) -> TriggerPattern {
        TriggerPattern(type == .spacer ? "1" : "", type)
    }

    /// This pattern as type: its text kept, but a spacer's lines start at 1, a colour pattern keeps only text that
    /// already names colours, and what a colour pattern names goes with it
    public func with(type: TriggerPatternType) -> TriggerPattern {
        if type == self.type { return self }
        if type == .spacer || self.type == .spacer || self.type == .color { return .new(type) }
        if type == .color { return TriggerPattern(ColorPattern.parse(text).text, type) }
        return TriggerPattern(text, type)
    }
}

/// A colour pattern's text, as the profile keeps it (`ANSI_COLORS_F{1}_B{IGNORE}`, Mudlet's
/// TTrigger::createColorPatternText()): each side an ANSI colour number, defaultColor for the game's default, or
/// anyColor to match any
public struct ColorPattern: Sendable, Hashable {
    public static let anyColor = -1
    public static let defaultColor = -2
    /// The highest ANSI colour number a side can name
    public static let maxAnsi = 255

    public var foreground: Int
    public var background: Int

    public init(foreground: Int, background: Int) {
        self.foreground = foreground
        self.background = background
    }

    /// Both sides match any colour, which Mudlet will not run: it wants one to match
    public var matchesNothing: Bool { foreground == Self.anyColor && background == Self.anyColor }

    /// The text the profile keeps: empty when it matchesNothing
    public var text: String {
        matchesNothing ? "" : "ANSI_COLORS_F{\(Self.side(foreground))}_B{\(Self.side(background))}"
    }

    private static func side(_ color: Int) -> String {
        switch color {
        case anyColor: "IGNORE"
        case defaultColor: "DEFAULT"
        default: String(color)
        }
    }

    /// As Mudlet's TTrigger::decodeColorPatternText(): text it does not read matches any colour on either side
    public static func parse(_ text: String) -> ColorPattern {
        let none = ColorPattern(foreground: anyColor, background: anyColor)
        guard text.hasPrefix("ANSI_COLORS_F{"), text.hasSuffix("}") else { return none }
        let parts = text.dropFirst("ANSI_COLORS_F{".count).dropLast().components(separatedBy: "}_B{")
        guard parts.count == 2, let fg = color(parts[0]), let bg = color(parts[1]) else { return none }
        return ColorPattern(foreground: fg, background: bg)
    }

    private static func color(_ side: String) -> Int? {
        switch side {
        case "DEFAULT": return defaultColor
        case "IGNORE": return anyColor
        default:
            guard !side.isEmpty, side.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(side) ?? anyColor
        }
    }
}

extension ScriptItemDetails.Trigger {
    /// The most lines a trigger's patterns may be spread over, as the desktop editor's Match control allows
    public static let maxMatchLines = 99
    /// The most lines a trigger keeps firing for, as the desktop editor's control allows
    public static let maxFireLines = 999

    /// The patterns as its page lists them: one with nothing in it where there is none, ready to be typed in, as the
    /// desktop editor's rows are. It is no change to the trigger until it is, and the engine saves no empty pattern, as
    /// the desktop's save does not.
    public var patternRows: [TriggerPattern] { patterns.isEmpty ? [.new(.substring)] : patterns }

    /// This with pattern in the row at index of patternRows, and without it where it is that one row, emptied
    public func withRow(_ pattern: TriggerPattern, at index: Int) -> Self {
        var trigger = self
        var rows = patternRows
        guard rows.indices.contains(index) else { return self }
        rows[index] = pattern
        trigger.patterns = rows == [.new(.substring)] ? [] : rows
        return trigger
    }

    /// This without the row at index of patternRows: with none where only an empty one is left, as it was before any
    public func withoutRow(at index: Int) -> Self {
        guard patterns.indices.contains(index) else { return self }
        var trigger = self
        trigger.patterns.remove(at: index)
        if trigger.patterns == [.new(.substring)] { trigger.patterns = [] }
        return trigger
    }

    /// This with one more row, after those the page lists
    public func withNewRow() -> Self {
        var trigger = self
        trigger.patterns = patternRows + [.new(.substring)]
        return trigger
    }

    /// lineDelta as the desktop editor's Match control sets it: -1 for Any, the lines for All. A trigger of one
    /// pattern is saved as Any whatever this says, as on the desktop.
    public func withMatchAll(_ all: Bool, lines: Int? = nil) -> Self {
        var trigger = self
        trigger.lineDelta = all ? Swift.min(Swift.max(lines ?? Swift.max(lineDelta, 0), 0), Self.maxMatchLines) : -1
        return trigger
    }
}

/// A part of a timer's time, as the desktop editor's four fields split it: what one of it is in milliseconds, and its
/// most
public enum TimePart: CaseIterable, Sendable {
    case hours, minutes, seconds, milliseconds

    public var millis: Int {
        switch self {
        case .hours: 3_600_000
        case .minutes: 60_000
        case .seconds: 1_000
        case .milliseconds: 1
        }
    }

    public var max: Int {
        switch self {
        case .hours: 23
        case .minutes, .seconds: 59
        case .milliseconds: 999
        }
    }

    /// That many milliseconds' part
    public func of(_ time: Int) -> Int { time / millis % (max + 1) }

    /// That many milliseconds with this part set to value, held to the part's range
    public func set(_ value: Int, in time: Int) -> Int {
        time + (Swift.min(Swift.max(value, 0), max) - of(time)) * millis
    }
}

/// The most columns a toolbar's field takes, as the desktop editor's does
public let maxBarColumns = 99

/// The keys a key binding is picked from on a phone, by their Qt::Key codes: those named, F1 to F12, digits, letters,
/// then the number pad's signs
public enum QtKeys {
    public static let escape = 0x0100_0000
    public static let tab = 0x0100_0001
    public static let backspace = 0x0100_0003
    public static let `return` = 0x0100_0004
    public static let enter = 0x0100_0005
    public static let insert = 0x0100_0006
    public static let delete = 0x0100_0007
    public static let pause = 0x0100_0008
    public static let home = 0x0100_0010
    public static let end = 0x0100_0011
    public static let left = 0x0100_0012
    public static let up = 0x0100_0013
    public static let right = 0x0100_0014
    public static let down = 0x0100_0015
    public static let pageUp = 0x0100_0016
    public static let pageDown = 0x0100_0017
    public static let space = 0x20
    public static let f1 = 0x0100_0030
    private static let functionKeys = 12
    private static let signs = "+-*/.".unicodeScalars.map { Int($0.value) }

    /// The keys with a name of their own, which the screen gives in the player's language
    public static let named = [
        escape, tab, backspace, `return`, enter, insert, delete, pause, home, end, left, up, right, down, pageUp,
        pageDown, space,
    ]

    public static let pickable: [Int] =
        named + Array(f1..<f1 + functionKeys) + Array(0x30...0x39) + Array(0x41...0x5A) + signs

    /// How a key with no name of its own is written: F1, a digit, a letter or a sign; nil for a named key or one not
    /// here
    public static func symbol(_ key: Int) -> String? {
        if (f1..<f1 + functionKeys).contains(key) { return "F\(key - f1 + 1)" }
        if (0x30...0x39).contains(key) || (0x41...0x5A).contains(key) || signs.contains(key) {
            return String(UnicodeScalar(UInt8(key)))
        }
        return nil
    }
}

/// The KeyModifiers whose bits modifiers has, in the order the desktop writes them
public func heldKeys(_ modifiers: Int) -> [KeyModifier] {
    KeyModifier.allCases.filter { modifiers & $0.bit != 0 }
}

/// modifiers with modifier held or not
public func withHeld(_ modifiers: Int, _ modifier: KeyModifier, _ held: Bool) -> Int {
    held ? modifiers | modifier.bit : modifiers & ~modifier.bit
}
