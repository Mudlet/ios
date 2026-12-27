// The rows the script editor's other designs list, apart from their screens: Android's ui/scripts/designs, treeRows
// (Workbench.kt) and pageEntries (OnePage.kt).

/// A row of the Workbench design's tree of one kind: an item, how deep it is, and how many items are directly in it
public struct TreeRow: Sendable, Hashable, Identifiable {
    public let item: ScriptItemInfo
    public let depth: Int
    public let children: Int

    public init(item: ScriptItemInfo, depth: Int, children: Int) {
        self.item = item
        self.depth = depth
        self.children = children
    }

    /// Unique in one kind's tree, which lists each item once
    public var id: Int { item.id }
}

/// items, one kind's as listed, as a tree with the items in open opened. What is in an opened item, a folder or an item
/// that holds others, is listed under it and a level deeper.
public func treeRows(_ items: [ScriptItemInfo], open: Set<Int>) -> [TreeRow] {
    let byParent = Dictionary(grouping: items, by: \.parent)
    var rows: [TreeRow] = []
    // A loop of parents would never end, so each item is listed once
    var seen: Set<Int> = []

    func list(_ parent: Int, depth: Int) {
        for item in byParent[parent] ?? [] where seen.insert(item.id).inserted {
            rows.append(TreeRow(item: item, depth: depth, children: byParent[item.id]?.count ?? 0))
            if open.contains(item.id) { list(item.id, depth: depth + 1) }
        }
    }
    list(0, depth: 0)
    return rows
}

/// What the One page design lists, in order: a heading for each kind's top level and each folder, and the items under
/// it
public enum PageEntry: Sendable, Hashable, Identifiable {
    case heading(Heading)
    case item(Item)
    case gone(Gone)

    /// The heading of the last folder of path, of kind, or of the kind's top level for none; count items are in it,
    /// folders aside, none of them listed while collapsed, and it is empty with no folder in it either
    public struct Heading: Sendable, Hashable {
        public let kind: ScriptItemKind
        /// The folders down to and including the heading's own
        public let path: [ScriptItemInfo]
        public let collapsed: Bool
        public let count: Int
        public let empty: Bool

        public init(kind: ScriptItemKind, path: [ScriptItemInfo], collapsed: Bool, count: Int, empty: Bool) {
            self.kind = kind
            self.path = path
            self.collapsed = collapsed
            self.count = count
            self.empty = empty
        }

        public var folder: ScriptItemInfo? { path.last }
        public var key: ScriptItemKey { ScriptItemKey(kind, folder?.id ?? 0) }
    }

    /// The item, index of the count under its heading, set in depth levels for an item inside another that is not a
    /// folder; a search's result has the folders it is in, where, and the places found in it
    public struct Item: Sendable, Hashable {
        public let kind: ScriptItemKind
        public let item: ScriptItemInfo
        public let index: Int
        public let count: Int
        public let depth: Int
        public let `where`: [ScriptItemInfo]?
        public let places: [ScriptSearchMatch]

        public init(
            kind: ScriptItemKind, item: ScriptItemInfo, index: Int, count: Int, depth: Int = 0,
            where: [ScriptItemInfo]? = nil, places: [ScriptSearchMatch] = []
        ) {
            self.kind = kind
            self.item = item
            self.index = index
            self.count = count
            self.depth = depth
            self.where = `where`
            self.places = places
        }

        public var key: ScriptItemKey { ScriptItemKey(kind, item.id) }
    }

    /// An item a script deleted while the player had changed it, named name in the changes
    public struct Gone: Sendable, Hashable {
        public let key: ScriptItemKey
        public let name: String

        public init(key: ScriptItemKey, name: String) {
            self.key = key
            self.name = name
        }
    }

    /// The heading's or the item's: a folder is listed only as a heading, and no item has the top level's id, 0
    public var key: ScriptItemKey {
        switch self {
        case .heading(let heading): heading.key
        case .item(let item): item.key
        case .gone(let gone): gone.key
        }
    }

    public var id: ScriptItemKey { key }

    public var kind: ScriptItemKind { key.kind }
}

/// The One page design's entries for kinds, in their order: each kind's top level, then each folder, depth first, with
/// the items under it. An item inside another that is not a folder (a trigger that chains from another, an offset
/// timer) comes after it, a level deeper; a folder, in a folder or in an item, comes after the items of its heading.
/// The headings in collapsed (a folder's key, or the kind's with id 0 for its top level) hide their items and the
/// folders in them.
public func pageEntries(
    _ lists: [ScriptItemKind: [ScriptItemInfo]], kinds: [ScriptItemKind], collapsed: Set<ScriptItemKey>
) -> [PageEntry] {
    var entries: [PageEntry] = []
    for kind in kinds {
        guard let items = lists[kind] else { continue }
        let byParent = Dictionary(grouping: items, by: \.parent)
        // A loop of parents would never end, so each item is listed once
        var seen: Set<Int> = []

        func section(_ path: [ScriptItemInfo]) {
            var listed: [(item: ScriptItemInfo, depth: Int)] = []
            var folders: [ScriptItemInfo] = []

            func gather(_ parent: Int, depth: Int) {
                for item in byParent[parent] ?? [] where seen.insert(item.id).inserted {
                    if item.folder {
                        folders.append(item)
                    } else {
                        listed.append((item, depth))
                        gather(item.id, depth: depth + 1)
                    }
                }
            }
            let parent = path.last?.id ?? 0
            gather(parent, depth: 0)
            let closed = collapsed.contains(ScriptItemKey(kind, parent))
            entries.append(
                .heading(
                    PageEntry.Heading(
                        kind: kind, path: path, collapsed: closed, count: listed.count,
                        empty: listed.isEmpty && folders.isEmpty)))
            if closed { return }
            entries += listed.enumerated().map {
                .item(PageEntry.Item(kind: kind, item: $1.item, index: $0, count: listed.count, depth: $1.depth))
            }
            for folder in folders { section(path + [folder]) }
        }
        section([])
    }
    return entries
}

/// A part of the One page design's list: rows one under another, or an item unfolded, its page where its row was
public enum PageSection: Sendable, Hashable, Identifiable {
    case rows([PageEntry])
    case unfolded(ScriptItemKey)

    public struct ID: Sendable, Hashable {
        public let key: ScriptItemKey
        public let unfolded: Bool

        public init(_ key: ScriptItemKey, unfolded: Bool) {
            self.key = key
            self.unfolded = unfolded
        }
    }

    /// The first row's, as no two sections have a row in common
    public var id: ID {
        switch self {
        case .rows(let entries): ID(entries[0].key, unfolded: false)
        case .unfolded(let key): ID(key, unfolded: true)
        }
    }
}

/// entries in sections, one for each heading and what is under it, with the item unfolded in one of its own: in its
/// row's place, or for a folder after its heading, which stays
public func pageSections(_ entries: [PageEntry], unfolded: ScriptItemKey?) -> [PageSection] {
    var sections: [PageSection] = []
    var rows: [PageEntry] = []

    func end() {
        if !rows.isEmpty { sections.append(.rows(rows)) }
        rows = []
    }
    for entry in entries {
        switch entry {
        case .heading(let heading):
            end()
            rows.append(entry)
            // The top level's heading is no item, so it is never the one unfolded
            if heading.folder != nil && entry.key == unfolded {
                end()
                sections.append(.unfolded(entry.key))
            }
        case .item, .gone:
            if entry.key == unfolded {
                end()
                sections.append(.unfolded(entry.key))
            } else {
                rows.append(entry)
            }
        }
    }
    end()
    return sections
}

/// Where the One page design's list is: the kind it shows, the headings whose items are hidden, and the item unfolded,
/// which has no Apply button: folding it, unfolding another or leaving the page applies what was changed
public struct OnePagePlace: Sendable {
    /// The kind shown alone, nil for all
    public var only: ScriptItemKind?
    public private(set) var collapsed: Set<ScriptItemKey> = []
    public private(set) var unfolded: ScriptItemKey?
    /// The row to bring into view, as one unfolded is taller than it was; nil again once it is
    public var target: ScriptItemKey?
    /// The line to go to in the Lua of the item unfolded, in place of a target; nil again once it is there
    public var line: Int?

    public init() {}

    public var kinds: [ScriptItemKind] { only.map { [$0] } ?? ScriptItemKind.allCases }

    /// Hides or shows what is under a heading
    public mutating func toggle(_ heading: ScriptItemKey) {
        if collapsed.remove(heading) == nil { collapsed.insert(heading) }
    }

    @MainActor
    public mutating func unfold(_ key: ScriptItemKey, in library: ScriptLibrary) {
        target = key
        line = nil
        guard key != unfolded else { return }
        apply(in: library)
        unfolded = library.openOrTell(key) || library.drafts[key] != nil ? key : nil
    }

    /// Reads the item unfolded again, as the page shows again: the game's scripts may have changed it since
    @MainActor
    public mutating func reopen(in library: ScriptLibrary) {
        if let key = unfolded, !library.openOrTell(key), library.drafts[key] == nil { unfolded = nil }
    }

    /// What the list shows: first the items a script deleted while they had changes, until those are discarded, then
    /// pageEntries
    @MainActor
    public func entries(in library: ScriptLibrary) -> [PageEntry] {
        library.goneDrafts.map { .gone(PageEntry.Gone(key: $0.key, name: $0.name)) }
            + pageEntries(library.lists, kinds: kinds, collapsed: collapsed)
    }

    /// Says why the item unfolded is gone, and follows it to the top of the list
    @MainActor
    public mutating func tellGone(in library: ScriptLibrary) {
        guard let key = unfolded else { return }
        _ = library.openOrTell(key)
        target = key
    }

    @MainActor
    public mutating func fold(in library: ScriptLibrary) {
        apply(in: library)
        target = unfolded
        unfolded = nil
    }

    /// Drops what was changed in the item unfolded, which folds if that is all there was of it
    @MainActor
    public mutating func discard(in library: ScriptLibrary) {
        guard let key = unfolded else { return }
        library.discard(key)
        if !library.isListed(key) { unfolded = nil }
    }

    /// Folds the item unfolded and applies nothing, as for one deleted, whose Undo gives its draft back
    public mutating func foldDeleted() { unfolded = nil }

    /// Folds the item unfolded where the list no longer shows it: hidden under a heading or with its kind, it is folded
    /// as by its button, which applies it; deleted, or in what was, it applies nothing
    @MainActor
    public mutating func foldHidden(in library: ScriptLibrary) {
        guard let key = unfolded,
            !entries(in: library).contains(where: { $0.key == key })
        else { return }
        if library.lists[key.kind]?.contains(where: { $0.id == key.id }) == true { apply(in: library) }
        unfolded = nil
    }

    /// Applies what was changed in the item unfolded, which stays so
    @MainActor
    public func apply(in library: ScriptLibrary) {
        if let unfolded, library.drafts[unfolded] != nil { library.apply(unfolded) }
    }

    /// Shows key's row or heading, whatever hides it now, as one just moved, and with it an item unfolded in it
    @MainActor
    public mutating func reveal(_ key: ScriptItemKey, in library: ScriptLibrary) {
        if only != nil { only = key.kind }
        collapsed.remove(ScriptItemKey(key.kind, 0))
        for above in (library.lists[key.kind] ?? []).path(to: key.id) where above.id != key.id {
            collapsed.remove(ScriptItemKey(key.kind, above.id))
        }
    }

    /// Goes to key, new or found by a search, whatever hides it now: an item unfolds, and a folder's heading shows what
    /// is under it, or the folder unfolds too where unfoldsFolder. To line of the Lua of one that unfolds, where given
    @MainActor
    public mutating func show(
        _ key: ScriptItemKey, in library: ScriptLibrary, unfoldsFolder: Bool = false, line: Int? = nil
    ) {
        reveal(key, in: library)
        collapsed.remove(key)
        let items = library.lists[key.kind] ?? []
        if !unfoldsFolder && items.first(where: { $0.id == key.id })?.folder == true {
            target = key
        } else {
            unfold(key, in: library)
            if let line, unfolded == key {
                self.line = line
                target = nil
            }
        }
    }
}
