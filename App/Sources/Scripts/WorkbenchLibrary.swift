import MudletCore
import SwiftUI

/// Where the Workbench library is: the kind it shows and the items opened in its tree. The library keeps it, so that a
/// search, which takes the tree's place, leaves it as it was.
struct WorkbenchPlace {
    var kind: ScriptItemKind = .trigger
    var open: Set<ScriptItemKey> = []
}

/// The Workbench design's library (Android's WorkbenchLibrary): a bar at the foot with a button for each kind, and the
/// kind's items as one tree, in dense rows that open in place, each with its switch. What holds items has a menu that
/// adds items in it, edits it and moves it, and a touch held on any other item one that moves it; the title bar's Add
/// adds them at the top level.
struct WorkbenchLibrary: View {
    let library: ScriptLibrary
    let errors: ErrorConsole
    /// Whose last lines are over the bar
    let game: GameSession?
    @Binding var place: WorkbenchPlace
    @Binding var path: [ScriptRoute]
    let toGame: () -> Void
    @State private var adding: ScriptAddRequest?

    private var kind: ScriptItemKind { place.kind }

    var body: some View {
        let items = library.lists[kind]
        List {
            ScriptLibraryExtras(errors: errors)
            Section {
                if let reason = library.unlisted[kind] {
                    Text(verbatim: reason).foregroundStyle(.secondary)
                }
                if let items {
                    if items.isEmpty {
                        Text(.scriptsFolderEmpty).foregroundStyle(.secondary)
                    }
                    let open = Set(place.open.filter { $0.kind == kind }.map(\.id))
                    ForEach(treeRows(items, open: open)) { row in
                        WorkbenchRow(
                            library: library, kind: kind, row: row, open: open.contains(row.id),
                            onTap: { tap(row) },
                            onEdit: { path.append(.item(ScriptItemKey(kind, row.id))) },
                            onAdd: { folder in
                                place.open.insert(ScriptItemKey(kind, row.id))
                                adding = ScriptAddRequest(kind: kind, parent: row.id, folder: folder)
                            })
                    }
                }
            }
            Section {
                EditorDesignRow()
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                GameStrip(game: game, place: .overBar, toGame: toGame)
                ScriptKindBar(
                    kind: Binding(get: { place.kind }, set: { if let kind = $0 { place.kind = kind } }),
                    lists: library.lists
                )
                .background(.bar)
            }
        }
        .toolbar {
            // A new item goes after those listed, so not before they are
            if items != nil {
                ToolbarItem(placement: .primaryAction) {
                    ScriptAddMenu(kind: kind, parent: nil, start: startAdding)
                }
            }
        }
        .background {
            if path.isEmpty && items != nil {
                ScriptAddKeys(kind: kind, parent: nil, start: startAdding)
            }
        }
        .movesScripts(library)
        .scriptAddQuestion($adding, library: library) { key, request in
            if request.folder {
                place.open.insert(key)
            } else {
                path.append(.item(key))
            }
        }
    }

    // What holds items opens or closes in place; the rest opens its page
    private func tap(_ row: TreeRow) {
        let key = ScriptItemKey(kind, row.id)
        if row.item.holdsItems(children: row.children) {
            if place.open.contains(key) { place.open.remove(key) } else { place.open.insert(key) }
        } else {
            path.append(.item(key))
        }
    }

    private func startAdding(folder: Bool) {
        adding = ScriptAddRequest(kind: kind, parent: 0, folder: folder)
    }
}

/// A row of the tree: set in by its depth, an arrow for what holds items, the item's name and what is to say of it, a
/// menu for what holds items, and its switch
private struct WorkbenchRow: View {
    let library: ScriptLibrary
    let kind: ScriptItemKind
    let row: TreeRow
    let open: Bool
    let onTap: () -> Void
    let onEdit: () -> Void
    let onAdd: (Bool) -> Void
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 16
    @Environment(\.scriptBeside) private var beside
    @Environment(\.scriptMoveTo) private var moveTo

    // A phone has no room for more levels
    private static let deepest = 5

    private var item: ScriptItemInfo { row.item }
    private var key: ScriptItemKey { ScriptItemKey(kind, item.id) }
    private var holds: Bool { item.holdsItems(children: row.children) }
    private var name: Text { Text(verbatim: item.shownName) }
    private var moves: ScriptMoves { ScriptMoves(library: library, key: key) }

    var body: some View {
        ScriptRowLayout {
            Button(action: onTap) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: holds ? (open ? "chevron.down" : "chevron.forward") : kind.symbol)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: indent)
                        .accessibilityHidden(true)
                    if item.folder {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        name.foregroundStyle(item.enabled ? .primary : .secondary)
                        ScriptRowStatus(library: library, key: key, item: item, children: row.children, saysOff: false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .accessibilityAddTraits(beside?.shown == .item(key) ? .isSelected : [])
            .accessibilityHint(
                holds
                    ? Text(open ? LocalizedStringResource.workbenchCloseFolder : .workbenchOpenFolder)
                    : Text(verbatim: "")
            )
            .scriptMoveActions(moves)
        } controls: {
            if holds { ScriptHolderMenu(name: item.shownName, entries: entries) }
            Toggle(isOn: Binding(get: { item.enabled }, set: { library.enable(key, $0) })) {
                name
            }
            .labelsHidden()
        }
        .contextMenu {
            if holds {
                entries
            } else {
                ScriptMoveButtons(moves: moves) { moveTo?(key) }
            }
        }
        .padding(.leading, indent * CGFloat(min(row.depth, Self.deepest)))
        .markedBeside(.item(key))
    }

    private var entries: ScriptHolderEntries {
        ScriptHolderEntries(kind: kind, item: item, moves: moves, onAdd: onAdd, onEdit: onEdit)
    }
}

/// What the menu of a row that holds items, item, has, or of a kind's top level for none: what can be added in it, its
/// page, then its moves
struct ScriptHolderEntries: View {
    let kind: ScriptItemKind
    let item: ScriptItemInfo?
    let moves: ScriptMoves?
    let onAdd: (Bool) -> Void
    let onEdit: () -> Void
    @Environment(\.scriptMoveTo) private var moveTo

    var body: some View {
        ScriptAddButtons(kind: kind, parent: item, start: onAdd)
        if let item {
            Button(action: onEdit) {
                Label {
                    Text(item.folder ? LocalizedStringResource.scriptsFolderEdit : .scriptsEdit)
                } icon: {
                    Image(systemName: "pencil")
                }
            }
        }
        if let moves {
            ScriptMoveButtons(moves: moves) { moveTo?(moves.key) }
        }
    }
}

/// The button of a row that holds items, called name, for the menu of its entries, which a touch held on the row opens
/// too
struct ScriptHolderMenu: View {
    let name: String
    let entries: ScriptHolderEntries

    var body: some View {
        Menu {
            entries
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityLabel(Text(.workbenchMenu(name)))
        }
        .buttonStyle(.borderless)
    }
}

/// A button for each kind, with its symbol and, once listed, how many items it has, folders aside, after one for them
/// all where a design shows them together; they scroll across where the screen is narrow
struct ScriptKindBar: View {
    /// The kind shown, nil for all
    @Binding var kind: ScriptItemKind?
    var offersAll = false
    let lists: [ScriptItemKind: [ScriptItemInfo]]

    private var choices: [ScriptItemKind?] { (offersAll ? [nil] : []) + ScriptItemKind.allCases }

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(choices, id: \.self) { each in
                    let button = Button {
                        kind = each
                    } label: {
                        if let each {
                            Label {
                                Text(title(each))
                            } icon: {
                                Image(systemName: each.symbol)
                            }
                        } else {
                            Text(.onePageAll)
                        }
                    }
                    .accessibilityAddTraits(each == kind ? .isSelected : [])
                    if each == kind {
                        button.buttonStyle(.borderedProminent)
                    } else {
                        button.buttonStyle(.bordered)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    private func title(_ of: ScriptItemKind) -> LocalizedStringResource {
        guard let items = lists[of] else { return of.plural }
        return .scriptsKindCount(String(localized: of.plural), items.filter { !$0.folder }.count)
    }
}
