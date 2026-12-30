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
    // By section, as a folder's heading stays beside the folder unfolded
    @AccessibilityFocusState private var focus: PageSection.ID?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 16

    // A phone has no room for more levels
    private static let deepest = 4

    var body: some View {
        let entries = place.entries(in: library)
        let hidden = place.unfolded.map { key in !entries.contains { $0.key == key } } ?? false
        let gone = place.unfolded.map { key in library.goneDrafts.contains { $0.key == key } } ?? false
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
            .onChange(of: gone) {
                if gone { place.tellGone(in: library) }
            }
            .onChange(of: place.line, initial: true) { _, line in
                guard line != nil else { return }
                // To the Lua, which goes to the line, and VoiceOver with it, once the list has made its row
                Task { @MainActor in list.scrollTo(LuaField.row, anchor: .top) }
            }
            .onChange(of: place.target, initial: true) { _, target in
                guard let target else { return }
                place.target = nil
                let id = PageSection.ID(target, unfolded: place.unfolded == target)
                // Once the list has the row, unfolded or folded
                Task { @MainActor in
                    if voiceOver {
                        list.scrollTo(id, anchor: .top)
                        // A list makes a row far away only once it has scrolled to it, and focus takes none that is not
                        // there
                        try? await Task.sleep(for: .milliseconds(100))
                        focus = id
                    } else {
                        withAnimation { list.scrollTo(id, anchor: .top) }
                    }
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
        .movesScripts(library) { key in
            // At once, as its new folder may hide it, which would fold it or an item unfolded in it
            place.reveal(key, in: library)
        } closed: {
            // VoiceOver goes to it only once the sheet has gone
            place.target = $0
        }
        .scriptAddQuestion($adding, library: library) { key, _ in place.show(key, in: library) }
        .onAppear { place.reopen(in: library) }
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
            .accessibilityFocused($focus, equals: PageSection.ID(heading.key, unfolded: false))
            if heading.empty && !heading.collapsed {
                Text(.scriptsFolderEmpty)
            }
        case .item(let item):
            // An item in it is listed under it, a level deeper, so its row does not say how many it holds
            ScriptRow(
                library: library, kind: item.kind, item: item.item, children: 0, saysLuaProblem: true, alike: true
            ) {
                place.unfold(item.key, in: library)
            }
            .padding(.leading, indent * CGFloat(min(item.depth, Self.deepest)))
            .id(PageSection.ID(item.key, unfolded: false))
            .accessibilityFocused($focus, equals: PageSection.ID(item.key, unfolded: false))
        case .gone(let gone):
            Button {
                place.unfold(gone.key, in: library)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: shownScriptName(gone.name))
                    Text(.onePageGone).font(.footnote)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .id(PageSection.ID(gone.key, unfolded: false))
            .accessibilityFocused($focus, equals: PageSection.ID(gone.key, unfolded: false))
        }
    }

    private var addMenu: some View {
        Menu {
            ForEach(ScriptItemKind.allCases, id: \.self) { kind in
                // The buttons' top level takes only a toolbar
                let request = ScriptAddRequest(kind: kind, parent: 0, folder: kind == .button)
                Button {
                    adding = request
                } label: {
                    Label {
                        Text(ScriptNew(request, parent: nil).title)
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

/// A kind's or a folder's heading: where it is, and a tap hides or shows what is under it. Its menu adds to it, and
/// edits and moves a folder, over the folders beside it, as the page lists folders after items; a folder has its
/// switch.
private struct OnePageHeading: View {
    let library: ScriptLibrary
    let heading: PageEntry.Heading
    let onTap: () -> Void
    let onAdd: (Bool) -> Void
    let onEdit: () -> Void

    var body: some View {
        let place = heading.kind.place(heading.path)
        let moves = heading.folder == nil ? nil : ScriptMoves(library: library, key: heading.key, alike: true)
        let entries = ScriptHolderEntries(
            kind: heading.kind, item: heading.folder, moves: moves, onAdd: onAdd, onEdit: onEdit)
        ScriptRowLayout {
            Button(action: onTap) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: heading.collapsed ? "chevron.forward" : "chevron.down")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: place)
                        if let folder = heading.folder {
                            ScriptRowStatus(
                                library: library, key: heading.key, item: folder, children: heading.count,
                                saysHolds: false, saysLuaProblem: true
                            )
                            .fontWeight(.regular)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.headline)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(Text(heading.collapsed ? LocalizedStringResource.onePageShow : .onePageHide))
            .scriptMoveActions(moves)
        } controls: {
            ScriptHolderMenu(name: place, entries: entries)
            if let folder = heading.folder {
                Toggle(isOn: Binding(get: { folder.enabled }, set: { library.enable(heading.key, $0) })) {
                    Text(verbatim: folder.shownName)
                }
                .labelsHidden()
            }
        }
        .contextMenu { entries }
    }
}

/// An item unfolded: its name with a button that folds it, why it does not run, its switch, what its kind has and its
/// Lua, and for a trigger the rest of its options behind a button. Done folds it, which applies it; Discard drops what
/// was changed; Move puts it in another folder, or a step up or down; Delete hides it with Undo offered.
private struct OnePageItem: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var place: OnePagePlace
    let focus: AccessibilityFocusState<PageSection.ID?>.Binding
    @State private var more = false
    @Environment(\.scriptMoveTo) private var moveTo

    private var moves: ScriptMoves { ScriptMoves(library: library, key: key, alike: true) }

    var body: some View {
        if let item = library.item(key) {
            let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
            Section {
                title(shownScriptName(item.name), symbol: item.folder ? "folder" : key.kind.symbol)
                // The saved item's: a draft keeps the error there was when it began
                if let error = library.problemButLua(key) {
                    ScriptItemNotice(error: error)
                }
                // Which has no field for its Lua to say it over
                if library.isButtonPackage(key), let problem = library.luaProblem(key) {
                    ScriptItemNotice(problem: problem)
                }
                ScriptItemSwitch(library: library, item: item)
            }
            ScriptNameField(name: binding.name)
            ScriptModuleNote(moves: moves)
            ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [], triggerOptions: false)
            if !library.isButtonPackage(key) {
                LuaField(code: binding.script, problem: library.luaProblem(key), line: $place.line)
            }
            if key.kind == .trigger {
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
        }
    }

    private func title(_ name: String, symbol: String) -> some View {
        HStack {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused(focus, equals: PageSection.ID(key, unfolded: true))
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
                place.discard(in: library)
            } label: {
                Text(.scriptsDiscard)
            }
            .disabled(library.drafts[key] == nil)
            // One a script deleted has only its changes to discard, and a module's folder neither moves nor goes
            if moves.item != nil && moves.stays != .module {
                ScriptMoveMenu(moves: moves, symbol: false) { moveTo?(key) }
                Button(role: .destructive) {
                    library.deleteLater(key, name: item.name)
                    place.foldDeleted()
                } label: {
                    Text(.scriptsDelete).foregroundStyle(Color.errorText)
                }
            }
        }
    }
}
