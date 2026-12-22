// The fields IEngine.scriptItem gives and editScriptItem takes, as typed values. The names and their values are
// THeadlessSession's, as Android's docs/protocol.md lists them under `scriptItem`.

/// An item of the script library, known across kinds: ids are unique within a kind only.
public struct ScriptItemKey: Sendable, Hashable {
    public var kind: ScriptItemKind
    public var id: Int

    public init(_ kind: ScriptItemKind, _ id: Int) {
        self.kind = kind
        self.id = id
    }
}


/// How a trigger's pattern matches, as the desktop editor's pattern types; one this app does not know is substring.
public enum TriggerPatternType: String, Sendable, Hashable, CaseIterable {
    case substring
    case regex
    case startOfLine
    case exact
    case lua
    /// Its text is the number of lines
    case spacer
    /// Its text is as the profile keeps it, as `ANSI_COLORS_F{1}_B{IGNORE}`
    case color
    case prompt
}

public struct TriggerPattern: Sendable, Hashable {
    public var text: String
    public var type: TriggerPatternType

    public init(_ text: String, _ type: TriggerPatternType) {
        self.text = text
        self.type = type
    }
}

/// A key held with a key binding's key: its bit in ScriptItemDetails.Key's modifiers, as Qt::KeyboardModifiers has it
public enum KeyModifier: Int, Sendable, Hashable, CaseIterable {
    case shift = 0x0200_0000
    case control = 0x0400_0000
    case alt = 0x0800_0000
    case meta = 0x1000_0000
    /// The key is one of the number pad's
    case keypad = 0x2000_0000

    public var bit: Int { rawValue }
}

/// Where a toolbar goes, as the desktop editor's button bar location
public enum BarLocation: String, Sendable, Hashable, CaseIterable {
    case top, left, right, floating
}

/// What an item has of its own kind, beside what every item has
public enum ScriptItemDetails: Sendable, Hashable {
    /// lineDelta is the lines its patterns may be spread over, -1 for a trigger of one line; fireLength the lines it
    /// stays open for; highlightFg and highlightBg 0xRRGGBB, nil to keep the text's colour
    public struct Trigger: Sendable, Hashable {
        public var patterns: [TriggerPattern]
        public var command: String
        public var lineDelta: Int
        public var matchAll: Bool
        public var filter: Bool
        public var fireLength: Int
        public var sound: Bool
        public var soundFile: String
        public var highlight: Bool
        public var highlightFg: Int?
        public var highlightBg: Int?

        public init(
            patterns: [TriggerPattern] = [], command: String = "", lineDelta: Int = -1, matchAll: Bool = false,
            filter: Bool = false, fireLength: Int = 0, sound: Bool = false, soundFile: String = "",
            highlight: Bool = false, highlightFg: Int? = nil, highlightBg: Int? = nil
        ) {
            self.patterns = patterns
            self.command = command
            self.lineDelta = lineDelta
            self.matchAll = matchAll
            self.filter = filter
            self.fireLength = fireLength
            self.sound = sound
            self.soundFile = soundFile
            self.highlight = highlight
            self.highlightFg = highlightFg
            self.highlightBg = highlightBg
        }
    }

    /// command is what it sends in place of what was typed
    public struct Alias: Sendable, Hashable {
        public var pattern: String
        public var command: String

        public init(pattern: String = "", command: String = "") {
            self.pattern = pattern
            self.command = command
        }
    }

    public struct Script: Sendable, Hashable {
        public var eventHandlers: [String]

        public init(eventHandlers: [String] = []) {
            self.eventHandlers = eventHandlers
        }
    }

    /// command is what it sends each time it fires, time how long it counts, in milliseconds, under a day. offset,
    /// which the engine alone sets, is true for a timer inside another, which counts once that one has fired.
    public struct Timer: Sendable, Hashable {
        public var command: String
        public var time: Int
        public var offset: Bool

        public init(command: String = "", time: Int = 0, offset: Bool = false) {
            self.command = command
            self.time = time
            self.offset = offset
        }
    }

    /// key is a Qt::Key, 0 for none, and modifiers the KeyModifier bits held with it. keyName, which the engine alone
    /// sets, is the two as the desktop writes them when the item was read, or empty for no key.
    public struct Key: Sendable, Hashable {
        public var command: String
        public var key: Int
        public var modifiers: Int
        public var keyName: String

        public init(command: String = "", key: Int = 0, modifiers: Int = 0, keyName: String = "") {
            self.command = command
            self.key = key
            self.modifiers = modifiers
            self.keyName = keyName
        }

        /// The key's name as the engine wrote it, in English, without the keys held; empty when it gave none
        public var engineKeyName: String {
            guard let range = keyName.range(of: " + ", options: .backwards) else { return keyName }
            return String(keyName[range.upperBound...])
        }
    }

    /// commandDown is what it sends when pressed and commandUp what a pushDown button sends when released; css its
    /// style sheet. location, vertical and columns, from 1, mean something for a toolbar.
    public struct Button: Sendable, Hashable {
        public var commandDown: String
        public var commandUp: String
        public var pushDown: Bool
        public var location: BarLocation
        public var vertical: Bool
        public var columns: Int
        public var css: String

        public init(
            commandDown: String = "", commandUp: String = "", pushDown: Bool = false, location: BarLocation = .top,
            vertical: Bool = false, columns: Int = 1, css: String = ""
        ) {
            self.commandDown = commandDown
            self.commandUp = commandUp
            self.pushDown = pushDown
            self.location = location
            self.vertical = vertical
            self.columns = columns
            self.css = css
        }
    }

    case trigger(Trigger)
    case alias(Alias)
    case script(Script)
    case timer(Timer)
    case key(Key)
    case button(Button)

    public var kind: ScriptItemKind {
        switch self {
        case .trigger: .trigger
        case .alias: .alias
        case .script: .script
        case .timer: .timer
        case .key: .key
        case .button: .button
        }
    }
}

/// All of an item's fields, as IEngine.scriptItem gives them and editScriptItem saves them: script is its Lua
public struct ScriptItem: Sendable, Hashable {
    public var id: Int
    public var parent: Int
    public var name: String
    public var folder: Bool
    public var enabled: Bool
    public var active: Bool
    public var package: String
    public var error: String
    public var script: String
    public var details: ScriptItemDetails

    public init(
        id: Int, parent: Int = 0, name: String = "", folder: Bool = false, enabled: Bool = true, active: Bool = true,
        package: String = "", error: String = "", script: String = "", details: ScriptItemDetails
    ) {
        self.id = id
        self.parent = parent
        self.name = name
        self.folder = folder
        self.enabled = enabled
        self.active = active
        self.package = package
        self.error = error
        self.script = script
        self.details = details
    }

    public var kind: ScriptItemKind { details.kind }
    public var key: ScriptItemKey { ScriptItemKey(kind, id) }

    /// Whether this, a draft, differs from saved in anything the item's page edits
    public func changed(from saved: ScriptItem?) -> Bool {
        guard let saved else { return true }
        return name != saved.name || script != saved.script || details != saved.details
    }

    /// This draft of applied, on previous instead: what differs from applied, field by field, and previous's for the rest
    public func rebased(from applied: ScriptItem, to previous: ScriptItem) -> ScriptItem {
        let old = applied.fields
        var fields = previous.fields.merging(fields.filter { old[$0.key] != $0.value }) { $1 }
        // What the engine gives and a save leaves out
        switch (details, previous.details) {
        case (.timer, .timer(let timer)): fields["offset"] = .bool(timer.offset)
        case (.key(let now), .key(let key)):
            fields["keyName"] = .string(fields["key"] == .int(key.key) ? key.keyName : now.keyName)
        default: break
        }
        var item = previous
        item.name = name == applied.name ? previous.name : name
        item.script = script == applied.script ? previous.script : script
        if details != applied.details { item.details = ScriptItem(kind: kind, fields: fields).details }
        return item
    }

    /// The item of that kind that the engine's fields describe; what they leave out, or give as another type, is as
    /// THeadlessSession's defaults
    public init(kind: ScriptItemKind, fields f: [String: Variant]) {
        let details: ScriptItemDetails
        switch kind {
        case .trigger:
            details = .trigger(
                .init(
                    patterns: f.list("patterns").compactMap { pattern -> TriggerPattern? in
                        guard case .map(let p) = pattern else { return nil }
                        return TriggerPattern(p.string("text"), TriggerPatternType(rawValue: p.string("type")) ?? .substring)
                    },
                    command: f.string("command"),
                    lineDelta: f.int("lineDelta", -1),
                    matchAll: f.bool("matchAll"),
                    filter: f.bool("filter"),
                    fireLength: f.int("fireLength"),
                    sound: f.bool("sound"),
                    soundFile: f.string("soundFile"),
                    highlight: f.bool("highlight"),
                    highlightFg: rgb(f.string("highlightFg")),
                    highlightBg: rgb(f.string("highlightBg"))
                ))
        case .alias:
            details = .alias(.init(pattern: f.string("pattern"), command: f.string("command")))
        case .script:
            details = .script(
                .init(
                    eventHandlers: f.list("eventHandlers").compactMap {
                        if case .string(let s) = $0 { s } else { nil }
                    }))
        case .timer:
            details = .timer(.init(command: f.string("command"), time: f.int("time"), offset: f.bool("offset")))
        case .key:
            details = .key(
                .init(
                    command: f.string("command"), key: f.int("key"), modifiers: f.int("modifiers"),
                    keyName: f.string("keyName")))
        case .button:
            details = .button(
                .init(
                    commandDown: f.string("commandDown"),
                    commandUp: f.string("commandUp"),
                    pushDown: f.bool("pushDown"),
                    location: BarLocation(rawValue: f.string("location")) ?? .top,
                    vertical: f.string("orientation") == "vertical",
                    columns: f.int("columns", 1),
                    css: f.string("css")
                ))
        }
        self.init(
            id: f.int("id"), parent: f.int("parent"), name: f.string("name"), folder: f.bool("folder"),
            enabled: f.bool("enabled"), active: f.bool("active"), package: f.string("package"),
            error: f.string("error"), script: f.string("script"), details: details)
    }

    /// What editScriptItem is to save: the name, the Lua and the fields of its kind that the player edits
    public var fields: [String: Variant] {
        var f: [String: Variant] = ["name": .string(name), "script": .string(script)]
        switch details {
        case .trigger(let t):
            f["patterns"] = .list(t.patterns.map { .map(["text": .string($0.text), "type": .string($0.type.rawValue)]) })
            f["command"] = .string(t.command)
            f["lineDelta"] = .int(t.lineDelta)
            f["matchAll"] = .bool(t.matchAll)
            f["filter"] = .bool(t.filter)
            f["fireLength"] = .int(t.fireLength)
            f["sound"] = .bool(t.sound)
            f["soundFile"] = .string(t.soundFile)
            f["highlight"] = .bool(t.highlight)
            f["highlightFg"] = .string(rgbText(t.highlightFg))
            f["highlightBg"] = .string(rgbText(t.highlightBg))
        case .alias(let a):
            f["pattern"] = .string(a.pattern)
            f["command"] = .string(a.command)
        case .script(let s):
            f["eventHandlers"] = .list(s.eventHandlers.map { .string($0) })
        case .timer(let t):
            f["command"] = .string(t.command)
            f["time"] = .int(t.time)
        case .key(let k):
            f["command"] = .string(k.command)
            f["key"] = .int(k.key)
            f["modifiers"] = .int(k.modifiers)
        case .button(let b):
            f["commandDown"] = .string(b.commandDown)
            f["commandUp"] = .string(b.commandUp)
            f["pushDown"] = .bool(b.pushDown)
            f["location"] = .string(b.location.rawValue)
            f["orientation"] = .string(b.vertical ? "vertical" : "horizontal")
            f["columns"] = .int(b.columns)
            f["css"] = .string(b.css)
        }
        return f
    }
}

/// "#rrggbb" as 0xRRGGBB; nil for empty or anything else
func rgb(_ text: String) -> Int? {
    let digits = text.dropFirst()
    guard text.count == 7, text.first == "#", digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16) else {
        return nil
    }
    return value
}

func rgbText(_ color: Int?) -> String {
    guard let color else { return "" }
    let hex = String(color & 0xFF_FFFF, radix: 16)
    return "#" + String(repeating: "0", count: 6 - hex.count) + hex
}

extension [String: Variant] {
    func string(_ key: String) -> String {
        if case .string(let s) = self[key] { s } else { "" }
    }

    func int(_ key: String, _ otherwise: Int = 0) -> Int {
        switch self[key] {
        case .int(let i): i
        case .double(let d) where d.rounded() == d && abs(d) < 1e15: Int(d)
        default: otherwise
        }
    }

    func bool(_ key: String) -> Bool {
        if case .bool(let b) = self[key] { b } else { false }
    }

    func list(_ key: String) -> [Variant] {
        if case .list(let l) = self[key] { l } else { [] }
    }
}
