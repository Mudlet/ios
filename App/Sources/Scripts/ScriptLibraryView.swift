import MudletCore
import SwiftUI

/// Where the script library goes, within its own navigation stack
enum ScriptRoute: Hashable {
    /// A kind's items in a folder, or in an item that holds others; 0 for the top level
    case folder(ScriptItemKind, Int)
    case item(ScriptItemKey)
    case variables
    case errors
    /// The page that makes a trigger from a line of the game's text, with the game's recent lines as they were when
    /// the line's menu opened it
    case triggerFromLine(String, recent: [String])
}

extension [ScriptRoute] {
    /// Leaves the first page of an item gone, with every page opened from it: an item's own, or the list of a folder
    /// or of an item that holds others. False when none was open.
    @discardableResult
    mutating func leave(_ gone: (ScriptItemKey) -> Bool) -> Bool {
        let at = firstIndex { route in
            switch route {
            case .item(let key): gone(key)
            case .folder(let kind, let id): id != 0 && gone(ScriptItemKey(kind, id))
            case .variables, .errors, .triggerFromLine: false
            }
        }
        guard let at else { return false }
        removeSubrange(at...)
        return true
    }
}

/// The profile's script library (Android's ScriptLibraryScreen): its kinds, the Variables view and the error console,
/// a search over every kind, and each kind's items a folder at a time. The game screen presents it, at the library or
/// with pages already open over it (`start`), the trigger made from a line of the game's text.
struct ScriptLibraryView: View {
    let library: ScriptLibrary
    let variables: LuaVariables
    let errors: ErrorConsole
    @State private var path: [ScriptRoute]
    @State private var query = ""
    @State private var options = ScriptSearchOptions()
    @FocusState private var searching: Bool
    @Environment(\.dismiss) private var dismiss

    init(library: ScriptLibrary, variables: LuaVariables, errors: ErrorConsole, start: [ScriptRoute] = []) {
        self.library = library
        self.variables = variables
        self.errors = errors
        _path = State(initialValue: start)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    kinds
                } else {
                    ScriptSearchResults(library: library, query: query, options: $options)
                }
            }
            .navigationTitle(Text(.scriptsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: Text(.scriptsSearchPrompt))
            .searchFocused($searching)
            .background {
                // Command-F, as a search field takes it in Apple's apps: a button no one sees, for its key command
                // alone, and only while this page is on top, so that Variables' own takes it there
                if path.isEmpty {
                    Button {
                        searching = true
                    } label: {
                        Text(.scriptsSearchPrompt)
                    }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.scriptsDone)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .primaryAction) {
                    ScriptHelpMenu()
                }
            }
            .navigationDestination(for: ScriptRoute.self) { route in
                switch route {
                case .folder(let kind, let parent):
                    ScriptFolderView(library: library, kind: kind, parent: parent, path: $path)
                case .item(let key):
                    ScriptItemView(library: library, key: key, path: $path)
                case .variables:
                    VariablesView(variables: variables)
                case .errors:
                    ErrorConsoleView(errors: errors, library: library, path: $path)
                case .triggerFromLine(let line, let recent):
                    TriggerFromLineView(library: library, line: line, recent: recent) { key in
                        // The trigger's page takes the maker's place, as on Android: Back from it is not Make again
                        if case .triggerFromLine = path.last { path.removeLast() }
                        path.append(.item(key))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            ScriptNoticeBar(library: library, path: $path)
        }
        .onAppear {
            for kind in ScriptItemKind.allCases { library.ask(kind) }
        }
        .onDisappear {
            library.close()
        }
    }

    private var kinds: some View {
        List {
            Section {
                ForEach(ScriptItemKind.allCases, id: \.self) { kind in
                    NavigationLink(value: ScriptRoute.folder(kind, 0)) {
                        LabeledContent {
                            if let items = library.lists[kind] {
                                // LabeledContent's secondary value falls short of the contrast the audit asks
                                Text(verbatim: items.filter { !$0.folder }.count.formatted())
                                    .foregroundStyle(.primary)
                            }
                        } label: {
                            Label {
                                Text(kind.plural)
                            } icon: {
                                Image(systemName: kind.symbol)
                            }
                        }
                    }
                }
            }
            Section {
                NavigationLink(value: ScriptRoute.variables) {
                    Label {
                        Text(.scriptsVariables)
                    } icon: {
                        Image(systemName: "x.squareroot")
                    }
                }
                NavigationLink(value: ScriptRoute.errors) {
                    ErrorConsoleRowLabel(errors: errors)
                }
            }
        }
    }
}

/// The kinds' names and symbols
extension ScriptItemKind {
    var plural: LocalizedStringResource {
        switch self {
        case .trigger: .scriptsKindTriggers
        case .alias: .scriptsKindAliases
        case .script: .scriptsKindScripts
        case .timer: .scriptsKindTimers
        case .key: .scriptsKindKeys
        case .button: .scriptsKindButtons
        }
    }

    var symbol: String {
        switch self {
        case .trigger: "bolt"
        case .alias: "arrow.right.circle"
        case .script: "scroll"
        case .timer: "timer"
        case .key: "keyboard"
        case .button: "button.horizontal"
        }
    }
}

/// A kind's items in one folder, or in an item that holds others, with what can be added there
struct ScriptFolderView: View {
    let library: ScriptLibrary
    let kind: ScriptItemKind
    let parent: Int
    @Binding var path: [ScriptRoute]
    @State private var adding: AddRequest?
    @State private var newName = ""

    private struct AddRequest: Identifiable {
        let folder: Bool
        var id: Bool { folder }
    }

    private var items: [ScriptItemInfo] { library.lists[kind] ?? [] }
    // The pages under it stay in the stack, so only the top one's keys add
    private var onTop: Bool { path.last == .folder(kind, parent) }
    private var folder: ScriptItemInfo? { items.first { $0.id == parent } }

    var body: some View {
        List {
            if let reason = library.unlisted[kind] {
                Text(verbatim: reason).foregroundStyle(.secondary)
            }
            ForEach(items.children(of: parent), id: \.id) { item in
                ScriptRow(library: library, kind: kind, item: item, children: items.children(of: item.id).count)
            }
        }
        .overlay {
            if library.lists[kind] != nil && items.children(of: parent).isEmpty {
                ContentUnavailableView {
                    Text(.scriptsFolderEmpty)
                }
            }
        }
        .navigationTitle(folder.map { Text(verbatim: $0.name) } ?? Text(kind.plural))
        .toolbar {
            if let folder, !folder.folder {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        path.append(.item(ScriptItemKey(kind, folder.id)))
                    } label: {
                        Text(.scriptsEdit)
                    }
                }
            }
            if let folder, folder.folder {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        path.append(.item(ScriptItemKey(kind, folder.id)))
                    } label: {
                        Text(.scriptsFolderEdit)
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                addMenu
            }
        }
        .background {
            if onTop, ScriptAdds(kind: kind, parent: folder) == .itemAndFolder {
                // The menu's choices on keys of their own: a shortcut inside a menu is only there while it is open
                Button {
                    startAdding(folder: false)
                } label: {
                    Text(.scriptsNewItem)
                }
                .keyboardShortcut("n", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                Button {
                    startAdding(folder: true)
                } label: {
                    Text(kind == .button ? LocalizedStringResource.scriptsNewMenu : .scriptsNewFolder)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .alert(
            Text(adding?.folder == true ? LocalizedStringResource.scriptsNewFolder : .scriptsNewItem),
            isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } }),
            presenting: adding
        ) { request in
            TextField(text: $newName) {
                Text(.scriptsName)
            }
            Button {
                add(folder: request.folder)
            } label: {
                Text(.scriptsAdd)
            }
            Button(role: .cancel) {
            } label: {
                Text(.scriptsCancel)
            }
        }
    }

    @ViewBuilder
    private var addMenu: some View {
        switch ScriptAdds(kind: kind, parent: folder) {
        case .nothing:
            EmptyView()
        case .toolbar:
            Button {
                startAdding(folder: true)
            } label: {
                Label {
                    Text(.scriptsNewToolbar)
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .keyboardShortcut(onTop ? KeyboardShortcut("n", modifiers: .command) : nil)
        case .itemAndFolder:
            Menu {
                Button {
                    startAdding(folder: false)
                } label: {
                    Label {
                        Text(.scriptsNewItem)
                    } icon: {
                        Image(systemName: kind.symbol)
                    }
                }
                Button {
                    startAdding(folder: true)
                } label: {
                    Label {
                        Text(kind == .button ? LocalizedStringResource.scriptsNewMenu : .scriptsNewFolder)
                    } icon: {
                        Image(systemName: "folder.badge.plus")
                    }
                }
            } label: {
                Label {
                    Text(.scriptsAdd)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        }
    }

    private func startAdding(folder: Bool) {
        newName = ""
        adding = AddRequest(folder: folder)
    }

    private func add(folder: Bool) {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard let key = library.add(kind, parent: parent, folder: folder, name: name) else { return }
        // The notice that it was added is this screen's to act on: a new folder is gone into, an item opens
        library.shown(.added(key, folder: folder))
        path.append(folder ? .folder(kind, key.id) : .item(key))
    }
}

/// An item's row: its name, what it matches or sends, the one thing most worth saying of it, and its switch. A tap goes
/// into what holds items and opens the rest. VoiceOver reads it as one, with the switch as its value.
struct ScriptRow: View {
    let library: ScriptLibrary
    let kind: ScriptItemKind
    let item: ScriptItemInfo
    let children: Int

    private var key: ScriptItemKey { ScriptItemKey(kind, item.id) }

    private var name: Text { item.name.isEmpty ? Text(.scriptsUnnamed) : Text(verbatim: item.name) }

    var body: some View {
        HStack {
            NavigationLink(value: item.holdsItems(children: children) ? ScriptRoute.folder(kind, item.id) : .item(key))
            {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: item.folder ? "folder" : kind.symbol)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        if !item.summary.isEmpty {
                            Text(verbatim: item.summary)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        status
                    }
                }
            }
            Toggle(isOn: Binding(get: { item.enabled }, set: { library.enable(key, $0) })) {
                name
            }
            .labelsHidden()
        }
        .swipeActions {
            if !item.isPackageFolderRow {
                deleteButton
            }
        }
        .contextMenu {
            Button {
                library.enable(key, !item.enabled)
            } label: {
                Label {
                    Text(item.enabled ? LocalizedStringResource.scriptsTurnOff : .scriptsTurnOn)
                } icon: {
                    Image(systemName: item.enabled ? "pause.circle" : "play.circle")
                }
            }
            if !item.isPackageFolderRow {
                deleteButton
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            library.deleteLater(key, name: item.name)
        } label: {
            Label {
                Text(.scriptsDelete)
            } icon: {
                Image(systemName: "trash")
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if library.drafts[key] != nil {
            Text(.scriptsRowDraft).font(.footnote).foregroundStyle(.orange)
        }
        switch item.rowStatus(children: children) {
        case .notRunning(let error):
            Text(.scriptsRowError(error)).font(.footnote).foregroundStyle(.red)
        case .holds(let count):
            Text(.scriptsRowHolds(count)).font(.footnote).foregroundStyle(.secondary)
        case .off:
            Text(.scriptsRowOff).font(.footnote).foregroundStyle(.secondary)
        case .idle:
            Text(.scriptsRowIdle).font(.footnote).foregroundStyle(.secondary)
        case .fromPackage(let name):
            Text(.scriptsRowPackage(name)).font(.footnote).foregroundStyle(.secondary)
        case nil:
            EmptyView()
        }
    }
}

extension ScriptItemInfo {
    /// A package's own folder, which its package keeps as it made it
    var isPackageFolderRow: Bool { folder && parent == 0 && !package.isEmpty }
}

/// What a search finds in every kind, with the folders each is in and, from the engine, where else the text is
struct ScriptSearchResults: View {
    let library: ScriptLibrary
    let query: String
    @Binding var options: ScriptSearchOptions

    var body: some View {
        let results = searchScripts(query, lists: library.lists, options: options, found: library.found)
        List {
            Section {
                Toggle(isOn: $options.caseSensitive) {
                    Text(.scriptsSearchMatchCase)
                }
                Toggle(isOn: $options.wholeWord) {
                    Text(.scriptsSearchWholeWords)
                }
            }
            Section {
                ForEach(results, id: \.self) { result in
                    let key = ScriptItemKey(result.kind, result.item.id)
                    NavigationLink(value: ScriptRoute.item(key)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: result.item.name)
                            Text(
                                verbatim: ([String(localized: result.kind.plural)] + result.folders.map(\.name))
                                    .joined(separator: " › ")
                            )
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            ForEach(Array(result.places.prefix(3).enumerated()), id: \.offset) { _, place in
                                Text(verbatim: place.text.trimmingCharacters(in: .whitespaces))
                                    .font(.footnote.monospaced())
                                    .lineLimit(1)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .overlay {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .task(id: [query, String(options.caseSensitive), String(options.wholeWord)]) {
            // Typing goes on: the engine is asked once it pauses
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            library.search(query, options: options)
        }
    }
}

/// The library's notices, one at a time, over its foot: an apply or a delete with its Undo, where an item went, and
/// what the engine refused, with why. VoiceOver says each as it shows.
struct ScriptNoticeBar: View {
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]

    var body: some View {
        if let notice = library.notices.first {
            HStack {
                Text(message(notice))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let undo = undo(notice) {
                    Button {
                        undo()
                        library.shown(notice)
                    } label: {
                        Text(.scriptsUndo)
                    }
                }
                Button {
                    finish(notice)
                } label: {
                    Image(systemName: "xmark")
                        .accessibilityLabel(Text(.scriptsDismiss))
                }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal)
            .task(id: notice) {
                AccessibilityNotification.Announcement(announcement(notice)).post()
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                finish(notice)
            }
        }
    }

    private func message(_ notice: ScriptNotice) -> LocalizedStringResource {
        switch notice {
        case .applied(let item, _, _): .scriptsNoticeApplied(item.name)
        case .added(let key, _): .scriptsNoticeAdded(library.saved[key]?.name ?? "")
        case .moved(let name, let into):
            if let into { .scriptsNoticeMoved(name, into) } else { .scriptsNoticeMovedTop(name) }
        case .deleted(_, let name): .scriptsNoticeDeleted(name)
        case .refused(let refusal): .scriptsNoticeRefused(refusal.reason)
        }
    }

    /// What VoiceOver says of notice: for an apply whose Lua does not compile, that too, as the page shows it only
    /// above the code
    private func announcement(_ notice: ScriptNotice) -> String {
        let said = String(localized: message(notice))
        guard case .applied(_, _, let problem?) = notice else { return said }
        let wrong =
            problem.line > 0
            ? LocalizedStringResource.scriptsLuaProblemAt(problem.line, problem.message)
            : .scriptsLuaProblem(problem.message)
        return said + " " + String(localized: wrong)
    }

    private func undo(_ notice: ScriptNotice) -> (() -> Void)? {
        switch notice {
        case .applied(_, let previous, _): { library.undo(previous) }
        case .deleted(let key, _): { library.keep(key) }
        default: nil
        }
    }

    private func finish(_ notice: ScriptNotice) {
        if case .deleted(let key, _) = notice {
            // Before the delete, while the library still knows what was in it
            path.leave { library.isIn($0, key) }
            library.commitDelete(key)
        }
        library.shown(notice)
    }
}
