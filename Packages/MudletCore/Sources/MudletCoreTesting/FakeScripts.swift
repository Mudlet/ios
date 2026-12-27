import Foundation
import MudletCore

/// A profile's triggers, aliases, scripts, timers, keys and buttons, and its Lua variables, as FakeEngine keeps them
/// for the script library: added, edited, switched, moved, deleted and searched as THeadlessSession does, as far as
/// the library tells the difference.
@MainActor
public final class FakeScripts {
    /// Each kind's items, depth first, each folder before what is in it
    public private(set) var items: [ScriptItemKind: [ScriptItem]] = [:]
    private var nextId = 1
    /// What checkLua says of code, and what an item whose Lua it is then cannot run for
    public var luaCheck: (String) -> LuaProblem? = { _ in nil }
    /// The folders of modules, which are neither moved nor deleted
    public var pinned: Set<ScriptItemKey> = []
    /// Why an item's fields are refused, while set
    public var refusesFields: String?
    /// Why an edit is refused, while set
    public var refusesEdits: String?
    /// The tables IEngine.variables lists, by path, the globals under none
    public var variables: [[VariableKey]: Variables] = [:]

    public init() {}

    /// Adds an item as a profile would have it, last in parent; its id
    @discardableResult
    public func put(_ item: ScriptItem) -> Int {
        var item = item
        item.id = nextId
        nextId += 1
        var list = items[item.kind] ?? []
        list.insert(item, at: endOfFolder(item.parent, in: list))
        items[item.kind] = list
        return item.id
    }

    func list(_ kind: ScriptItemKind) -> [ScriptItemInfo] {
        let list = items[kind] ?? []
        return list.map { item in
            ScriptItemInfo(
                id: item.id, parent: item.parent, name: item.name, folder: item.folder, enabled: item.enabled,
                active: runs(item, in: list), package: item.package, error: item.error, summary: summary(item),
                pinned: pinned.contains(item.key))
        }
    }

    func fields(_ kind: ScriptItemKind, _ id: Int) throws(EngineRefusal) -> [String: Variant] {
        let item = try find(kind, id)
        var fields = item.fields
        fields["id"] = .int(item.id)
        fields["parent"] = .int(item.parent)
        fields["folder"] = .bool(item.folder)
        fields["enabled"] = .bool(item.enabled)
        fields["active"] = .bool(runs(item, in: items[kind] ?? []))
        fields["package"] = .string(item.package)
        fields["error"] = .string(item.error)
        if case .timer(let timer) = item.details { fields["offset"] = .bool(timer.offset) }
        if case .key(let key) = item.details { fields["keyName"] = .string(key.keyName) }
        return fields
    }

    func add(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int {
        if parent != 0 {
            guard try find(kind, parent).folder else { throw EngineRefusal("an item can be added only to a folder") }
        }
        let details: ScriptItemDetails =
            switch kind {
            case .trigger: .trigger(.init())
            case .alias: .alias(.init())
            case .script: .script(.init())
            case .timer: .timer(.init())
            case .key: .key(.init())
            case .button: .button(.init())
            }
        // As the desktop, a new timer or button starts off
        let on = kind != .timer && kind != .button
        var list = items[kind] ?? []
        let item = ScriptItem(
            id: nextId, parent: parent, name: name, folder: folder, enabled: on, active: on, details: details)
        nextId += 1
        let siblings = list.indices.filter { list[$0].parent == parent }
        let at = position < siblings.count ? siblings[max(position, 0)] : endOfFolder(parent, in: list)
        list.insert(item, at: at)
        items[kind] = list
        return item.id
    }

    func edit(_ kind: ScriptItemKind, _ id: Int, fields: [String: Variant]) throws(EngineRefusal) {
        let item = try find(kind, id)
        if let refusesEdits { throw EngineRefusal(refusesEdits) }
        var merged = try self.fields(kind, id)
        merged.merge(fields) { $1 }
        var edited = ScriptItem(kind: kind, fields: merged)
        edited.name = edited.name.trimmingCharacters(in: .whitespaces)
        // As TLuaInterpreter::compile() words it
        edited.error =
            luaCheck(edited.script).map {
                "Lua syntax error:[string \"\(kind): \(edited.name)\"]:\($0.line): \($0.message)"
            } ?? ""
        edited.enabled = item.enabled
        // As the desktop's save and the engine's
        if case .trigger(var trigger) = edited.details {
            trigger.patterns.removeAll { $0.text.isEmpty && $0.type != .prompt && $0.type != .spacer }
            edited.details = .trigger(trigger)
        }
        replace(edited)
    }

    func enable(_ kind: ScriptItemKind, _ id: Int, _ enabled: Bool) throws(EngineRefusal) {
        var item = try find(kind, id)
        item.enabled = enabled
        replace(item)
    }

    func move(_ kind: ScriptItemKind, _ id: Int, parent: Int, position: Int) throws(EngineRefusal) {
        try checkNotPinned(kind, id)
        var list = items[kind] ?? []
        let moving = subtree(id, in: list)
        if moving.contains(parent) { throw EngineRefusal("an item cannot go into itself") }
        if parent != 0 {
            guard try find(kind, parent).folder else { throw EngineRefusal("an item can go only into a folder") }
        }
        var taken = list.filter { moving.contains($0.id) }
        list.removeAll { moving.contains($0.id) }
        taken[0].parent = parent
        let siblings = list.indices.filter { list[$0].parent == parent }
        let at = position < siblings.count ? siblings[max(position, 0)] : endOfFolder(parent, in: list)
        list.insert(contentsOf: taken, at: at)
        items[kind] = list
    }

    func delete(_ kind: ScriptItemKind, _ id: Int) throws(EngineRefusal) {
        _ = try find(kind, id)
        try checkNotPinned(kind, id)
        let gone = subtree(id, in: items[kind] ?? [])
        items[kind]?.removeAll { gone.contains($0.id) }
    }

    func search(_ text: String, caseSensitive: Bool, limit: Int) -> ScriptSearch {
        var matches: [ScriptSearchMatch] = []
        for kind in ScriptItemKind.allCases {
            for item in items[kind] ?? [] {
                let fields: [(ScriptSearchField, String)] = [(.name, item.name)]
                    + item.script.split(separator: "\n", omittingEmptySubsequences: false).map { (.lua, String($0)) }
                var line = 0
                for (field, value) in fields {
                    let range = value.range(of: text, options: caseSensitive ? [] : .caseInsensitive)
                    if let range {
                        matches.append(
                            ScriptSearchMatch(
                                kind: kind, item: item.id, name: item.name, field: field,
                                index: field == .lua ? line : 0, text: value,
                                start: value.utf16.distance(from: value.startIndex, to: range.lowerBound)))
                    }
                    if field == .lua { line += 1 }
                }
            }
        }
        return ScriptSearch(matches: Array(matches.prefix(limit)), more: matches.count > limit)
    }

    func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables {
        guard var level = variables[path] else { throw EngineRefusal("no table at that path") }
        if !showHidden {
            level.hiddenLeftOut = level.variables.count { $0.hidden }
            level.variables.removeAll { $0.hidden }
        }
        return level
    }

    private func find(_ kind: ScriptItemKind, _ id: Int) throws(EngineRefusal) -> ScriptItem {
        guard let item = items[kind]?.first(where: { $0.id == id }) else {
            throw EngineRefusal("no \(kind) with the id \(id)")
        }
        return item
    }

    private func checkNotPinned(_ kind: ScriptItemKind, _ id: Int) throws(EngineRefusal) {
        if pinned.contains(ScriptItemKey(kind, id)) { throw EngineRefusal("a module's own folder stays") }
    }

    private func replace(_ item: ScriptItem) {
        guard let at = items[item.kind]?.firstIndex(where: { $0.id == item.id }) else { return }
        items[item.kind]?[at] = item
    }

    private func subtree(_ id: Int, in list: [ScriptItem]) -> Set<Int> {
        var inside: Set<Int> = [id]
        for item in list where inside.contains(item.parent) { inside.insert(item.id) }
        return inside
    }

    // Where an item added last to parent goes in a depth-first list: after the last of what is in it
    private func endOfFolder(_ parent: Int, in list: [ScriptItem]) -> Int {
        if parent == 0 { return list.count }
        let inside = subtree(parent, in: list)
        return (list.lastIndex { inside.contains($0.id) } ?? list.count - 1) + 1
    }

    private func runs(_ item: ScriptItem, in list: [ScriptItem]) -> Bool {
        guard item.enabled, item.error.isEmpty else { return false }
        guard item.parent != 0, let parent = list.first(where: { $0.id == item.parent }) else { return true }
        return runs(parent, in: list)
    }

    private func summary(_ item: ScriptItem) -> String {
        switch item.details {
        case .trigger(let t): t.patterns.map(\.text).joined(separator: "\n")
        case .alias(let a): a.pattern
        case .script(let s): s.eventHandlers.joined(separator: "\n")
        case .timer(let t):
            [TimePart.hours, .minutes, .seconds].map { pad($0.of(t.time), 2) }.joined(separator: ":") + "."
                + pad(TimePart.milliseconds.of(t.time), 3)
        case .key(let k): k.keyName
        case .button(let b): b.commandDown
        }
    }

    private func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(width - text.count, 0)) + text
    }
}
