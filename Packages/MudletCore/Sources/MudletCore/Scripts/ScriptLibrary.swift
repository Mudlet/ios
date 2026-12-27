import Observation

/// What the script library has to tell the player, one at a time
public enum ScriptNotice: Sendable, Hashable {
    /// item as an apply saved it, with what the engine found wrong with its Lua then; Undo saves previous again
    case applied(item: ScriptItem, previous: ScriptItem, problem: LuaProblem?)
    /// A new item or folder, to open
    case added(ScriptItemKey, folder: Bool)
    /// The item named name moved into the folder named into, nil for the top level; to place there, for a step among
    /// its items
    case moved(name: String, into: String?, place: ScriptPlace? = nil)
    /// key, named name, hidden until its Undo is no longer offered
    case deleted(ScriptItemKey, name: String)
    /// The engine refused what was asked, for reason, in English
    case refused(EngineRefusal)
}

/// An item's place, number from 1, among the count shown where it is
public struct ScriptPlace: Sendable, Hashable {
    public var number: Int
    public var count: Int

    public init(_ number: Int, of count: Int) {
        self.number = number
        self.count = count
    }
}

/// The profile's triggers, aliases, scripts, timers, keys and buttons as the script library shows and edits them
/// (Android's ScriptItemsClient): each kind's items as the engine last listed them, the fields of the items opened,
/// and the drafts of those, which live here so that leaving the page for the game keeps them. The engine answers each
/// call at once, on the main thread.
@MainActor @Observable
public final class ScriptLibrary {
    public let engine: any IEngine

    /// Each kind's items as the engine last listed them, without those whose delete can still be undone; absent until
    /// first asked for
    public private(set) var lists: [ScriptItemKind: [ScriptItemInfo]] = [:]
    /// The items opened, as the engine last gave them
    public private(set) var saved: [ScriptItemKey: ScriptItem] = [:]
    /// What the player has changed of the items opened and not applied: each differs from what saved has
    public private(set) var drafts: [ScriptItemKey: ScriptItem] = [:]
    /// Why the engine would not give the fields of an item, in English, until it is asked for again
    public private(set) var unopened: [ScriptItemKey: String] = [:]
    /// Why the engine would not list a kind, in English, until it is asked for again
    public private(set) var unlisted: [ScriptItemKind: String] = [:]
    /// The items deleted whose Undo is still offered: hidden from the lists, and deleted once commitDelete
    public private(set) var deleting: [ScriptItemKey] = []
    /// What the screens are to tell the player, the oldest first; each is taken off once shown
    public private(set) var notices: [ScriptNotice] = []
    /// The engine's answer to the last search
    public private(set) var found: ScriptSearchAnswer?

    private var listed: [ScriptItemKind: [ScriptItemInfo]] = [:]
    /// The item whose last apply its page's switch made as it switched it on, so that one Undo takes back both
    private var switchedOnByApply: ScriptItemKey?
    private var problems: [ScriptItemKey: (code: String, problem: LuaProblem)] = [:]
    /// What is wrong with the Lua of the items saved, for those whose error it is
    private var savedProblems: [ScriptItemKey: LuaProblem] = [:]

    /// The most places the engine's search gives
    public static let searchLimit = 200

    public init(engine: any IEngine) {
        self.engine = engine
    }

    /// The draft of key, or what the engine last gave of it
    public func item(_ key: ScriptItemKey) -> ScriptItem? { drafts[key] ?? saved[key] }

    /// What is wrong with key's Lua, as the engine found when it was last applied or loaded, for as long as that is
    /// still the item's code: nil once the code is changed, as a problem in code that is no longer there says nothing
    public func luaProblem(_ key: ScriptItemKey) -> LuaProblem? {
        if let problem = problems[key]?.problem { return problem }
        // The drafts last, as reading them tells a row of each key typed
        guard let problem = savedProblems[key], drafts[key].map({ $0.script == saved[key]?.script }) ?? true
        else { return nil }
        return problem
    }

    /// What is wrong with the Lua of key's item as saved, whatever its draft has
    public func savedLuaProblem(_ key: ScriptItemKey) -> LuaProblem? { savedProblems[key] }

    /// Why key's item as saved does not run, as Mudlet says it, but for what is wrong with its Lua, which luaProblem
    /// says; nil where nothing else is
    public func problemButLua(_ key: ScriptItemKey) -> String? {
        guard let error = saved[key]?.error, !error.isEmpty, LuaProblem(error: error) == nil else { return nil }
        return error
    }

    /// Lists kind's items again
    public func ask(_ kind: ScriptItemKind) {
        do throws(EngineRefusal) {
            let items = try engine.scriptItems(kind)
            listed[kind] = items
            // Read again where a script changed the item, and what is wrong with it, since it was read; and read where
            // its Lua has a mistake, whose line is told only from the Lua
            for item in items {
                let key = ScriptItemKey(kind, item.id)
                // One the engine refused to give has its kind listed again, which would ask for it without end
                guard unopened[key] == nil else { continue }
                if saved[key].map({ $0.error != item.error }) ?? (LuaProblem(error: item.error) != nil) { open(key) }
            }
            unlisted[kind] = nil
        } catch {
            unlisted[kind] = error.reason
        }
        showLists()
    }

    /// Asks the engine where text is in the profile's items, as the desktop editor's search finds it, which found then
    /// has; a refusal is not told the player, as the library still shows what it finds without the engine
    public func search(_ text: String, options: ScriptSearchOptions) {
        let answer =
            try? engine.searchScriptItems(
                text, caseSensitive: options.caseSensitive, wholeWord: options.wholeWord, limit: Self.searchLimit)
        found = answer.map { ScriptSearchAnswer(text: text, options: options, search: $0) }
    }

    /// Reads the fields of key, which saved then has, or unopened why not
    public func open(_ key: ScriptItemKey) {
        unopened[key] = nil
        do throws(EngineRefusal) {
            store(ScriptItem(kind: key.kind, fields: try engine.scriptItem(key.kind, item: key.id)))
        } catch {
            saved[key] = nil
            unopened[key] = error.reason
            // It is likely gone from the list too
            ask(key.kind)
        }
    }

    /// Reads the fields of key as open does, and lists its kind again, as a script may have switched it; tells why not
    /// where the engine refused, as for one that a script deleted, which is then listed no more; whether it opened
    public func openOrTell(_ key: ScriptItemKey) -> Bool {
        open(key)
        guard let reason = unopened[key] else {
            ask(key.kind)
            return true
        }
        tell(.refused(EngineRefusal(reason)))
        return false
    }

    /// changed is what the player has made of its item: its draft, or none when it is as saved has the item
    public func edit(_ changed: ScriptItem) {
        drafts[changed.key] = changed.changed(from: saved[changed.key]) ? changed : nil
        dropStaleProblem(changed.key)
    }

    /// Whether key has a draft whose Lua is not the item's as saved
    public func changesLua(_ key: ScriptItemKey) -> Bool {
        drafts[key].map { $0.script != saved[key]?.script } ?? false
    }

    public func discard(_ key: ScriptItemKey) {
        drafts[key] = nil
        dropStaleProblem(key)
    }

    /// Saves key's draft, and tells .applied, whose Undo is undo. Its Lua is saved whether or not it compiles, as the
    /// desktop editor's save does, and the engine is asked what is wrong with it, which luaProblem then says. False
    /// when there is no draft or the engine refused.
    @discardableResult
    public func apply(_ key: ScriptItemKey) -> Bool {
        guard let draft = drafts[key] else { return false }
        let previous = saved[key]
        let problem = engine.checkLua(draft.script)
        do throws(EngineRefusal) {
            try engine.editScriptItem(key.kind, item: key.id, fields: draft.fields)
        } catch {
            tell(.refused(error))
            // A script may have deleted it
            ask(key.kind)
            return false
        }
        problems[key] = problem.map { (draft.script, $0) }
        drafts[key] = nil
        open(key)
        // The engine keeps a name as the player gave it, trimmed, or an alias's pattern for none
        ask(key.kind)
        // An Undo of an earlier apply of this item would lose this one, and another's would be taken for this one's
        switchedOnByApply = nil
        notices.removeAll { if case .applied = $0 { true } else { false } }
        if let previous, let item = saved[key] { tell(.applied(item: item, previous: previous, problem: problem)) }
        return true
    }

    /// Saves key's draft as apply does, but where its Lua was changed and does not compile it stays a draft: for when
    /// the library closes, which takes the notice that would say so away, and its Undo
    public func applyUnlessItBreaks(_ key: ScriptItemKey) {
        guard let draft = drafts[key] else { return }
        if draft.script != saved[key]?.script, let problem = engine.checkLua(draft.script) {
            // Said on its row when the library opens again
            problems[key] = (draft.script, problem)
            return
        }
        apply(key)
    }

    /// Saves previous over what an apply saved, as the Undo of .applied; what the player changed since stays a draft,
    /// without what is undone, which applying it would save again
    public func undo(_ previous: ScriptItem) {
        // First, or what is given back would run
        let switchesOff = switchedOnByApply == previous.key
        if switchesOff { enable(previous.key, false) }
        do throws(EngineRefusal) {
            try engine.editScriptItem(previous.kind, item: previous.id, fields: previous.fields)
        } catch {
            if switchesOff { enable(previous.key, true) }
            tell(.refused(error))
            return
        }
        if var draft = drafts[previous.key] {
            // From the item as it was applied and as it is, whichever the draft began with: a script may have changed it
            // between
            for case .applied(let applied, previous, _) in notices { draft = draft.rebased(from: applied, to: previous) }
            if let now = saved[previous.key] { draft = draft.rebased(from: now, to: previous) }
            drafts[previous.key] = draft
        }
        problems[previous.key] = engine.checkLua(previous.script).map { (previous.script, $0) }
        open(previous.key)
        ask(previous.kind)
    }

    /// Makes an item of kind, or a folder, named name, last in parent, and tells .added; its key, or nil where the
    /// engine refused
    @discardableResult
    public func add(_ kind: ScriptItemKind, parent: Int, folder: Bool, name: String) -> ScriptItemKey? {
        let position = (listed[kind] ?? []).filter { $0.parent == parent }.count
        let id: Int
        do throws(EngineRefusal) {
            id = try engine.addScriptItem(kind, parent: parent, position: position, folder: folder, name: name)
        } catch {
            tell(.refused(error))
            return nil
        }
        let key = ScriptItemKey(kind, id)
        ask(kind)
        open(key)
        tell(.added(key, folder: folder))
        return key
    }

    /// Makes a trigger named name that matches pattern, last at the top level, and saves it, so that it runs; tells
    /// .added, and where the engine made it but did not save the pattern, why after it. Its key, or nil where the
    /// engine refused to make it
    @discardableResult
    public func addTrigger(name: String, pattern: TriggerPattern) -> ScriptItemKey? {
        // Past the end, which the engine takes as last: the triggers may not have been listed, or Lua added more since
        let position = Int(Int32.max)
        let id: Int
        do throws(EngineRefusal) {
            id = try engine.addScriptItem(.trigger, parent: 0, position: position, folder: false, name: name)
        } catch {
            tell(.refused(error))
            return nil
        }
        let key = ScriptItemKey(.trigger, id)
        var refusal: EngineRefusal?
        do throws(EngineRefusal) {
            var item = ScriptItem(kind: .trigger, fields: try engine.scriptItem(.trigger, item: id))
            if case .trigger(var trigger) = item.details {
                trigger.patterns = [pattern]
                item.details = .trigger(trigger)
            }
            try engine.editScriptItem(.trigger, item: id, fields: item.fields)
        } catch {
            refusal = error
        }
        ask(.trigger)
        open(key)
        tell(.added(key, folder: false))
        if let refusal { tell(.refused(refusal)) }
        return key
    }

    /// Switches key on or off, and lists its kind again, as those in a folder follow it
    public func enable(_ key: ScriptItemKey, _ enabled: Bool) {
        if switchedOnByApply == key { switchedOnByApply = nil }
        do throws(EngineRefusal) {
            try engine.enableScriptItem(key.kind, item: key.id, enabled: enabled)
        } catch {
            tell(.refused(error))
        }
        if saved[key] != nil { open(key) }
        ask(key.kind)
    }

    /// Switches key on or off from its page, whose changes not applied are saved before it is switched on, so that what
    /// runs is what the page shows: a new timer has no time until then, and Mudlet switches none of those on. Not
    /// switched on where the engine refused them.
    public func enableAsShown(_ key: ScriptItemKey, _ enabled: Bool) {
        let applies = enabled && drafts[key] != nil
        if applies, !apply(key) { return }
        // As the apply read it: the game's Lua may have switched it on since the page showed it off
        let wasOn = saved[key]?.enabled == true
        enable(key, enabled)
        if applies, !wasOn, saved[key]?.enabled == true { switchedOnByApply = key }
    }

    /// Moves key last into the folder parent, 0 for the top level, as a drag in the desktop editor does, and tells
    /// .moved
    public func move(_ key: ScriptItemKey, into parent: Int) {
        let items = listed[key.kind] ?? []
        let position = items.filter { $0.parent == parent && $0.id != key.id }.count
        do throws(EngineRefusal) {
            try engine.moveScriptItem(key.kind, item: key.id, parent: parent, position: position)
        } catch {
            tell(.refused(error))
            return
        }
        let name = items.first { $0.id == key.id }?.name ?? ""
        let into = parent == 0 ? nil : items.first { $0.id == parent }?.name ?? ""
        ask(key.kind)
        if saved[key] != nil { open(key) }
        tellMoved(.moved(name: name, into: into))
    }

    /// Whether step has an item to move key past
    public func canStep(_ key: ScriptItemKey, up: Bool, alike: Bool = false) -> Bool {
        stepOf(key, up: up, alike: alike) != nil
    }

    /// Moves key before the item over it, or for not up after the one under it, as stepPosition has it, and tells
    /// .moved with its place then. False with nothing to move it past, or where the engine refused.
    @discardableResult
    public func step(_ key: ScriptItemKey, up: Bool, alike: Bool = false) -> Bool {
        // A step counts places, which a script may have changed since they were listed
        ask(key.kind)
        guard let (item, position) = stepOf(key, up: up, alike: alike) else { return false }
        do throws(EngineRefusal) {
            try engine.moveScriptItem(key.kind, item: key.id, parent: item.parent, position: position)
        } catch {
            tell(.refused(error))
            return false
        }
        ask(key.kind)
        let items = lists[key.kind] ?? []
        let siblings = items.children(of: item.parent).filter { !alike || $0.folder == item.folder }
        // Moved, it may run, and a script delete itself or be moved again
        guard let at = siblings.firstIndex(where: { $0.id == key.id }) else { return true }
        let into = item.parent == 0 ? nil : items.first { $0.id == item.parent }?.name ?? ""
        tellMoved(.moved(name: item.name, into: into, place: ScriptPlace(at + 1, of: siblings.count)))
        return true
    }

    // The item key as listed, with the position a step puts it at
    private func stepOf(_ key: ScriptItemKey, up: Bool, alike: Bool) -> (ScriptItemInfo, Int)? {
        let items = listed[key.kind] ?? []
        guard let item = items.first(where: { $0.id == key.id }) else { return nil }
        return items.stepPosition(item, up: up, shown: lists[key.kind] ?? [], alike: alike).map { (item, $0) }
    }

    // Where an item was a step ago is not worth its turn: moved step by step, each would wait out the last's notice
    private func tellMoved(_ notice: ScriptNotice) {
        notices.removeAll { if case .moved = $0 { true } else { false } }
        tell(notice)
    }

    /// Hides key from the lists, with .deleted offering Undo; it is deleted at commitDelete
    public func deleteLater(_ key: ScriptItemKey, name: String) {
        if !deleting.contains(key) { deleting.append(key) }
        showLists()
        // Its Undo would put back an item now gone
        notices.removeAll { if case .applied(let item, _, _) = $0 { item.key == key } else { false } }
        tell(.deleted(key, name: name))
    }

    /// Undo of deleteLater: key shows again
    public func keep(_ key: ScriptItemKey) {
        deleting.removeAll { $0 == key }
        showLists()
    }

    /// Deletes key, if its Undo was still offered, and lists its kind again; .deleted's Undo goes with it
    public func commitDelete(_ key: ScriptItemKey) {
        guard deleting.contains(key) else { return }
        deleting.removeAll { $0 == key }
        notices.removeAll { if case .deleted(let deleted, _) = $0 { deleted == key } else { false } }
        // With what is in it, which goes too
        let inside = Set(saved.keys).union(drafts.keys).filter { isIn($0, key) }
        do throws(EngineRefusal) {
            try engine.deleteScriptItem(key.kind, item: key.id)
        } catch {
            tell(.refused(error))
        }
        ask(key.kind)
        // Not what the engine kept, or a script had moved out of it
        for gone in inside where !isListed(gone) {
            saved[gone] = nil
            drafts[gone] = nil
            problems[gone] = nil
        }
    }

    /// Deletes every item whose Undo is still offered, as the screen that offered it goes
    public func commitDeletes() {
        for key in deleting { commitDelete(key) }
    }

    /// As the library's screens go: deletes every item whose Undo is still offered, and takes off the notices that
    /// offer one or open an item, as an Undo of an apply when they show again could save an old version over a newer
    /// one; what the engine refused, of the deletes too, stays, to be told
    public func close() {
        notices.removeAll {
            switch $0 {
            case .applied, .added, .deleted: true
            case .moved, .refused: false
            }
        }
        commitDeletes()
    }

    /// Whether the engine last listed key, as it still does one whose delete can be undone; not one a script deleted
    public func isListed(_ key: ScriptItemKey) -> Bool { listed[key.kind]?.contains { $0.id == key.id } == true }

    /// The drafts of items a script deleted, which no list shows
    public var goneDrafts: [ScriptItem] {
        drafts.values.filter { listed[$0.kind] != nil && !isListed($0.key) && !deleting.contains($0.key) }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    /// Whether key is folder, or is in it or in a folder within it
    public func isIn(_ key: ScriptItemKey, _ folder: ScriptItemKey) -> Bool {
        guard key.kind == folder.kind else { return false }
        let items = listed[key.kind] ?? []
        var id = key.id
        while id != 0 {
            if id == folder.id { return true }
            guard let parent = items.first(where: { $0.id == id })?.parent else { return false }
            id = parent
        }
        return false
    }

    /// Takes notice off notices, once a screen has shown it
    public func shown(_ notice: ScriptNotice) {
        if let at = notices.firstIndex(of: notice) { notices.remove(at: at) }
    }

    // The screens show the first notice until it is taken off, so one that equals the one before it would never show
    private func tell(_ notice: ScriptNotice) {
        if notices.last != notice { notices.append(notice) }
    }

    private func showLists() {
        var shown: [ScriptItemKind: [ScriptItemInfo]] = [:]
        for (kind, items) in listed { shown[kind] = items.withoutHidden(kind, deleting) }
        lists = shown
    }

    // A draft the engine's item no longer differs from is none
    private func store(_ item: ScriptItem) {
        saved[item.key] = item
        // Checked, as the error of all but a script names the last line for an "end" too many before it: Mudlet runs
        // their Lua inside a function, which that ends
        let problem = LuaProblem(error: item.error).map { engine.checkLua(item.script) ?? $0 }
        if savedProblems[item.key] != problem { savedProblems[item.key] = problem }
        if drafts[item.key]?.changed(from: item) == false { drafts[item.key] = nil }
        dropStaleProblem(item.key)
    }

    private func dropStaleProblem(_ key: ScriptItemKey) {
        // Only where there is one, as setting it tells each row that reads one, at each key typed
        if let problem = problems[key], problem.code != item(key)?.script { problems[key] = nil }
    }
}
