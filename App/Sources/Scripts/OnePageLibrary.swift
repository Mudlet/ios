import MudletCore
import SwiftUI

/// The One page design, the whole editor on one page (Android's OnePage): every kind's items in one list under headings
/// that name their folder, narrowed by a button for each kind. A tap unfolds an item where it is, with its fields and
/// its Lua; folding it, unfolding another or leaving the page applies what was changed, with Undo offered, so there is
/// no Apply button.
struct OnePageLibrary: View {
    let library: ScriptLibrary
    let errors: ErrorConsole
    @Binding var place: OnePagePlace
    @Binding var path: [ScriptRoute]
    @State private var adding: ScriptAddRequest?
    @AccessibilityFocusState private var focus: ScriptItemKey?
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 16

    // A phone has no room for more levels
    private static let deepest = 4

    var body: some View {
        let entries = pageEntries(library.lists, kinds: place.kinds, collapsed: place.collapsed)
        let hidden = place.unfolded.map { key in !entries.contains { $0.key == key } } ?? false
        ScrollViewReader { list in
            List {
                ScriptLibraryExtras(errors: errors)
                Section {
                    ScriptKindBar(kind: $place.only, offersAll: true, lists: library.lists)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    Text(.onePageHint).sectionFooter()
                }
                ForEach(place.kinds, id: \.self) { kind in
                    if let reason = library.unlisted[kind] {
                        Section { Text(verbatim: reason) }
                    }
                }
                ForEach(pageSections(entries, unfolded: place.unfolded)) { section in
                    switch section {
                    case .rows(let rows):
                        Section {
                            ForEach(rows) { row($0) }
                        }
                    case .unfolded(let key):
                        OnePageItem(library: library, key: key, place: $place, focus: $focus)
                    }
                }
                Section {
                    EditorDesignRow()
                }
            }
            .onChange(of: hidden, initial: true) {
                if hidden { place.foldHidden(in: library) }
            }
            .onChange(of: place.target, initial: true) { _, target in
                guard let target else { return }
                place.target = nil
                let id = PageSection.ID(target, unfolded: place.unfolded == target)
                // Once the list has the row, unfolded or folded
                Task { @MainActor in
                    withAnimation { list.scrollTo(id, anchor: .top) }
                    focus = target
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { addMenu }
        }
        .background {
            if path.isEmpty {
                if let kind = place.only, library.lists[kind] != nil {
                    ScriptAddKeys(kind: kind, parent: nil) { startAdding(kind, 0, folder: $0) }
                }
                if place.unfolded != nil {
                    // Here, as the item's own Done is in a row the list drops once it is scrolled away
                    Button {
                        place.fold(in: library)
                    } label: {
                        Text(.onePageDone)
                    }
                    .keyboardShortcut("s", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .scriptAddAlert($adding, library: library) { key, _ in place.show(key, in: library) }
        .onAppear {
            if let key = place.unfolded { library.open(key) }
        }
    }

    @ViewBuilder
    private func row(_ entry: PageEntry) -> some View {
        switch entry {
        case .heading(let heading):
            OnePageHeading(
                library: library, heading: heading,
                onTap: { place.toggle(heading.key) },
                onAdd: { startAdding(heading.kind, heading.key.id, folder: $0) },
                onEdit: { place.unfold(heading.key, in: library) }
            )
            .id(PageSection.ID(heading.key, unfolded: false))
            .accessibilityFocused($focus, equals: heading.key)
            if heading.empty && !heading.collapsed {
                Text(.scriptsFolderEmpty)
            }
        case .item(let item):
            // An item in it is listed under it, a level deeper, so its row does not say how many it holds
            ScriptRow(
                library: library, kind: item.kind, item: item.item, children: 0, problem: library.luaProblem(item.key)
            ) {
                place.unfold(item.key, in: library)
            }
            .padding(.leading, indent * CGFloat(min(item.depth, Self.deepest)))
            .id(PageSection.ID(item.key, unfolded: false))
            .accessibilityFocused($focus, equals: item.key)
        }
    }

    private var addMenu: some View {
        Menu {
            ForEach(ScriptItemKind.allCases, id: \.self) { kind in
                Button {
                    startAdding(kind, 0, folder: ScriptAdds(kind: kind, parent: nil) == .toolbar)
                } label: {
                    Label {
                        Text(kind.newTitle)
                    } icon: {
                        Image(systemName: kind.symbol)
                    }
                }
                // A new item goes after those listed, so not before they are
                .disabled(library.lists[kind] == nil)
            }
        } label: {
            Label {
                Text(.scriptsAdd)
            } icon: {
                Image(systemName: "plus")
            }
        }
    }

    private func startAdding(_ kind: ScriptItemKind, _ parent: Int, folder: Bool) {
        adding = ScriptAddRequest(kind: kind, parent: parent, folder: folder)
    }
}

extension ScriptItemKind {
    /// What the Add menu calls a new one at the kind's top level, where the buttons take only a toolbar
    fileprivate var newTitle: LocalizedStringResource {
        switch self {
        case .trigger: .scriptsNewTrigger
        case .alias: .scriptsNewAlias
        case .script: .scriptsNewScript
        case .timer: .scriptsNewTimer
        case .key: .scriptsNewKey
        case .button: .scriptsNewToolbar
        }
    }
}

/// A kind's or a folder's heading: where it is, and a tap hides or shows what is under it. Its menu adds to it, and
/// edits a folder; a folder has its switch.
private struct OnePageHeading: View {
    let library: ScriptLibrary
    let heading: PageEntry.Heading
    let onTap: () -> Void
    let onAdd: (Bool) -> Void
    let onEdit: () -> Void

    var body: some View {
        let place = heading.kind.place(heading.path)
        HStack {
            Button(action: onTap) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: heading.collapsed ? "chevron.forward" : "chevron.down")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: place)
                        if let folder = heading.folder {
                            ScriptRowStatus(
                                library: library, key: heading.key, item: folder, children: heading.count,
                                saysHolds: false, problem: library.luaProblem(heading.key)
                            )
                            .fontWeight(.regular)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.headline)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(Text(heading.collapsed ? LocalizedStringResource.onePageShow : .onePageHide))
            ScriptHolderMenu(kind: heading.kind, item: heading.folder, name: place, onAdd: onAdd, onEdit: onEdit)
            if let folder = heading.folder {
                Toggle(isOn: Binding(get: { folder.enabled }, set: { library.enable(heading.key, $0) })) {
                    Text(verbatim: folder.shownName)
                }
                .labelsHidden()
            }
        }
    }
}

/// An item unfolded: its name with a button that folds it, why it does not run, what its kind has and its Lua, and for a
/// trigger the rest of its options behind a button. Done folds it, which applies it; Discard drops what was changed;
/// Move puts it in another folder; Delete hides it with Undo offered.
private struct OnePageItem: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var place: OnePagePlace
    let focus: AccessibilityFocusState<ScriptItemKey?>.Binding
    @State private var more = false
    @State private var moving = false

    var body: some View {
        if let item = library.item(key) {
            let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
            Section {
                let name = shownScriptName(item.name)
                title(Text(verbatim: name), name: name, symbol: item.folder ? "folder" : key.kind.symbol)
                // The saved item's: a draft keeps the error there was when it began
                if let error = library.saved[key]?.error, !error.isEmpty {
                    ScriptItemNotice(error: error)
                }
            }
            Section {
                TextField(text: binding.name) {
                    Text(.scriptsName)
                }
                .autocorrectionDisabled()
            } header: {
                Text(.scriptsName).sectionHeading()
            }
            ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [], triggerOptions: false)
            if !item.isPackageFolder {
                LuaField(code: binding.script, problem: library.luaProblem(key))
            }
            if key.kind == .trigger && !item.folder {
                Section {
                    Button {
                        more.toggle()
                    } label: {
                        Label {
                            Text(more ? LocalizedStringResource.onePageFewer : .onePageMore)
                        } icon: {
                            Image(systemName: more ? "chevron.up" : "chevron.down")
                        }
                    }
                }
                if more { TriggerOptions(trigger: binding.trigger) }
            }
            actions(item)
        } else {
            Section {
                title(Text(.scriptsItemUnopened), name: shownScriptName(""), symbol: key.kind.symbol)
                if let reason = library.unopened[key] { Text(verbatim: reason) }
            }
        }
    }

    private func title(_ text: Text, name: String, symbol: String) -> some View {
        HStack {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            text
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(focus, equals: key)
            Button {
                place.fold(in: library)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityLabel(Text(.onePageFold(name)))
            }
            .buttonStyle(.borderless)
        }
        .id(PageSection.ID(key, unfolded: true))
    }

    private func actions(_ item: ScriptItem) -> some View {
        Section {
            Button {
                place.fold(in: library)
            } label: {
                Text(.onePageDone)
            }
            Button {
                library.discard(key)
            } label: {
                Text(.scriptsDiscard)
            }
            .disabled(library.drafts[key] == nil)
            Button {
                moving = true
            } label: {
                Text(.scriptsMove)
            }
            .disabled(library.moveTargets(key).isEmpty)
            .sheet(isPresented: $moving) {
                ScriptMoveSheet(library: library, item: item, targets: library.moveTargets(key)) {
                    // Its new folder may be hidden, or far from here
                    place.show(key, in: library)
                }
            }
            if !item.isPackageFolder {
                Button(role: .destructive) {
                    library.deleteLater(key, name: item.name)
                    place.foldDeleted()
                } label: {
                    Text(.scriptsDelete)
                }
            }
        }
    }
}
