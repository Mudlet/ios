// The rows the script editor's other designs list, apart from their screens: Android's ui/scripts/designs, treeRows
// (Workbench.kt) and pageEntries (OnePage.kt).

/// A row of the Workbench design's tree: an item, how deep it is, and how many items are directly in it
public struct TreeRow: Sendable, Hashable {
    public var item: ScriptItemInfo
    public var depth: Int
    public var children: Int
}

/// items, one kind's as listed, as a tree with those in open opened: what is in each, a folder or an item that holds
/// others (`holdsItems`), under it and a level deeper
public func treeRows(_ items: [ScriptItemInfo], open: Set<Int>) -> [TreeRow] {
    let byParent = Dictionary(grouping: items, by: \.parent)
    var rows: [TreeRow] = []
    // A loop of parents would never end, so each item is listed once
    var seen: Set<Int> = []

    func list(_ parent: Int, depth: Int) {
        for item in byParent[parent] ?? [] where seen.insert(item.id).inserted {
            let children = byParent[item.id]?.count ?? 0
            rows.append(TreeRow(item: item, depth: depth, children: children))
            if open.contains(item.id) && item.holdsItems(children: children) { list(item.id, depth: depth + 1) }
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

    /// The heading of folder of kind, or of the kind's top level for none, inside the folders of path; count items are
    /// listed under it, and none while collapsed
    public struct Heading: Sendable, Hashable {
        public var kind: ScriptItemKind
        public var folder: ScriptItemInfo?
        public var path: [ScriptItemInfo]
        public var collapsed: Bool
        public var count: Int

        public var key: ScriptItemKey { ScriptItemKey(kind, folder?.id ?? 0) }
    }

    /// The item, index of the count under its heading, set in depth levels for an item inside another that is not a
    /// folder
    public struct Item: Sendable, Hashable {
        public var kind: ScriptItemKind
        public var item: ScriptItemInfo
        public var index: Int
        public var count: Int
        public var depth: Int

        public var key: ScriptItemKey { ScriptItemKey(kind, item.id) }
    }

    /// A folder's heading and its own entry would share a key, so each says which it is
    public enum ID: Sendable, Hashable {
        case heading(ScriptItemKey)
        case item(ScriptItemKey)
    }

    public var id: ID {
        switch self {
        case .heading(let heading): .heading(heading.key)
        case .item(let item): .item(item.key)
        }
    }

    public var kind: ScriptItemKind {
        switch self {
        case .heading(let heading): heading.kind
        case .item(let item): item.kind
        }
    }
}

/// The One page design's entries for kinds: each kind's top level, then each folder, depth first, with the items under
/// it; an item inside another that is not a folder (a trigger that chains from another, an offset timer) comes after
/// it, a level deeper, and a folder inside one comes after the items of its heading. The folders in collapsed hide
/// their items and the folders in them.
public func pageEntries(
    _ lists: [ScriptItemKind: [ScriptItemInfo]], kinds: [ScriptItemKind], collapsed: Set<ScriptItemKey>
) -> [PageEntry] {
    var entries: [PageEntry] = []
    for kind in kinds {
        guard let items = lists[kind] else { continue }
        let byParent = Dictionary(grouping: items, by: \.parent)
        // A loop of parents would never end, so each item is listed once
        var seen: Set<Int> = []

        func section(_ folder: ScriptItemInfo?, path: [ScriptItemInfo]) {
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
            gather(folder?.id ?? 0, depth: 0)
            let closed = collapsed.contains(ScriptItemKey(kind, folder?.id ?? 0))
            entries.append(
                .heading(PageEntry.Heading(kind: kind, folder: folder, path: path, collapsed: closed, count: listed.count)))
            if closed { return }
            for (index, entry) in listed.enumerated() {
                entries.append(
                    .item(
                        PageEntry.Item(
                            kind: kind, item: entry.item, index: index, count: listed.count, depth: entry.depth)))
            }
            for sub in folders { section(sub, path: path + [sub]) }
        }
        section(nil, path: [])
    }
    return entries
}
