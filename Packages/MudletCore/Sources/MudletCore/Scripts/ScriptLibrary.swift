import Observation

/// What the script library has to tell the player, one at a time
public enum ScriptNotice: Sendable, Hashable {
    /// item as an apply saved it, with what the engine found wrong with its Lua then; Undo saves previous again
    case applied(item: ScriptItem, previous: ScriptItem, problem: LuaProblem?)
    /// A new item or folder, to open
    case added(ScriptItemKey, folder: Bool)
    /// The item named name moved into the folder named into, nil for the top level
    case moved(name: String, into: String?)
    /// key, named name, hidden until its Undo is no longer offered
    case deleted(ScriptItemKey, name: String)
    /// The engine refused what was asked, for reason, in English
    case refused(EngineRefusal)
}

/// The profile's triggers, aliases, scripts, timers, keys and buttons as the script library shows and edits them
/// (Android's ScriptItemsClient): each kind's items as the engine last listed them, the fields of the items opened,
/// and the drafts of those, which live here so that leaving the page for the game keeps them. The engine answers each
/// call at once, on the main thread.
@MainActor @Observable
public final class ScriptLibrary {
    private let engine: any IEngine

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
    /// How often the Lua of an item was changed under its field other than by typing there: a Discard, an Undo, a script
    public private(set) var luaReplaced: [ScriptItemKey: Int] = [:]
    /// What the screens are to tell the player, the oldest first; each is taken off once shown
    public private(set) var notices: [ScriptNotice] = []
    /// The engine's answer to the last search
    public private(set) var found: ScriptSearchAnswer?

    private var listed: [ScriptItemKind: [ScriptItemInfo]] = [:]
    private var problems: [ScriptItemKey: (code: String, problem: LuaProblem)] = [:]

    /// The most places the engine's search gives
    public static let searchLimit = 200

    public init(engine: any IEngine) {
        self.engine = engine
    }

    /// The draft of key, or what the engine last gave of it
    public func item(_ key: ScriptItemKey) -> ScriptItem? { drafts[key] ?? saved[key] }

    /// What the engine found wrong with key's Lua when it was last applied, for as long as that is still the item's
    /// code: nil once the code is changed, as a problem in code that is no longer there says nothing
    public func luaProblem(_ key: ScriptItemKey) -> LuaProblem? { problems[key]?.problem }

    /// Lists kind's items again
    public func ask(_ kind: ScriptItemKind) {
        do throws(EngineRefusal) {
            listed[kind] = try engine.scriptItems(kind)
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

    /// Reads the fields of key as open does, and tells why not where the engine refused, as for one that a script
    /// deleted, which is then listed no more; whether it opened
    public func openOrTell(_ key: ScriptItemKey) -> Bool {
        open(key)
        guard let reason = unopened[key] else { return true }
        tell(.refused(EngineRefusal(reason)))
        return false
    }

    /// changed is what the player has made of its item: its draft, or none when it is as saved has the item
    public func edit(_ changed: ScriptItem) {
        drafts[changed.key] = changed.changed(from: saved[changed.key]) ? changed : nil
        dropStaleProblem(changed.key)
    }

    public func discard(_ key: ScriptItemKey) {
        let before = item(key)?.script
        drafts[key] = nil
        countReplaced(key, before: before)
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
        // Read while the draft is there, as its Lua is what the field has and the engine now does
        open(key)
        drafts[key] = nil
        // The engine keeps a name as the player gave it, trimmed, or an alias's pattern for none
        ask(key.kind)
        // An Undo of an earlier apply of this item would lose this one, and another's would be taken for this one's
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
        do throws(EngineRefusal) {
            try engine.editScriptItem(previous.kind, item: previous.id, fields: previous.fields)
        } catch {
            tell(.refused(error))
            return
        }
        if let draft = drafts[previous.key], let applied = saved[previous.key] {
            let before = draft.script
            drafts[previous.key] = draft.rebased(from: applied, to: previous)
            countReplaced(previous.key, before: before)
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
        do throws(EngineRefusal) {
            try engine.enableScriptItem(key.kind, item: key.id, enabled: enabled)
        } catch {
            tell(.refused(error))
        }
        if saved[key] != nil { open(key) }
        ask(key.kind)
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
        tell(.moved(name: name, into: into))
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
        let before = self.item(item.key)?.script
        saved[item.key] = item
        if drafts[item.key]?.changed(from: item) == false { drafts[item.key] = nil }
        countReplaced(item.key, before: before)
        dropStaleProblem(item.key)
    }

    private func countReplaced(_ key: ScriptItemKey, before: String?) {
        if let before, let now = item(key)?.script, now != before { luaReplaced[key, default: 0] += 1 }
    }

    private func dropStaleProblem(_ key: ScriptItemKey) {
        // Only where there is one, as setting it tells each row that reads one, at each key typed
        if let problem = problems[key], problem.code != item(key)?.script { problems[key] = nil }
    }
}
