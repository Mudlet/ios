import MudletCore
import SwiftUI

/// Where the script library goes, within its own navigation stack
enum ScriptRoute: Hashable {
    /// A kind's items in a folder, or in an item that holds others; 0 for the top level
    case folder(ScriptItemKind, Int)
    case item(ScriptItemKey)
    /// An item's page, at a line of its Lua, as from the error console
    case lua(ScriptItemKey, line: Int)
    /// A part of an item, in the Recipes design, over the item's own page; line is its Lua's to go to
    case recipe(ScriptItemKey, RecipePart, line: Int?)
    case variables
    case errors
    /// The page that makes a trigger from a line of the game's text, with the game's recent lines as they were when
    /// the line's menu opened it
    case triggerFromLine(String, recent: [String])

    /// Whether it is the page of key's item, at a line or not
    func isPage(of key: ScriptItemKey) -> Bool {
        switch self {
        case .item(key), .lua(key, _): true
        default: false
        }
    }
}

extension [ScriptRoute] {
    /// Leaves the first page of an item gone, with every page opened from it: an item's own, or the list of a folder
    /// or of an item that holds others. False when none was open.
    @discardableResult
    mutating func leave(_ gone: (ScriptItemKey) -> Bool) -> Bool {
        let at = firstIndex { route in
            switch route {
            case .item(let key), .lua(let key, _), .recipe(let key, _, _): gone(key)
            case .folder(let kind, let id): id != 0 && gone(ScriptItemKey(kind, id))
            case .variables, .errors, .triggerFromLine: false
            }
        }
        guard let at else { return false }
        removeSubrange(at...)
        return true
    }

    /// Has the last page be the item's, in place of a line of its Lua or, in Recipes, a part of it over the item's own:
    /// another design's page would go to the line again, or has no such part
    mutating func leaveLine() {
        if case .recipe = last { removeLast() }
        if case .lua(let key, _) = last { self[count - 1] = .item(key) }
    }
}

/// The profile's script library (Android's ScriptLibraryScreen): its kinds, the Variables view and the error console,
/// a search over every kind, and each kind's items a folder at a time. The game screen presents it, at the library or
/// with pages already open over it (`start`), the trigger made from a line of the game's text. On an iPad's wide window
/// an item's page, Variables and the error console open beside the library, as on Android, but in One page, which has
/// its items in the list.
struct ScriptLibraryView: View {
    let library: ScriptLibrary
    let variables: LuaVariables
    let errors: ErrorConsole
    @State private var path: [ScriptRoute]
    @State private var query = ""
    @State private var options = ScriptSearchOptions()
    @State private var workbench = WorkbenchPlace()
    @State private var onePage = OnePagePlace()
    @State private var recipesKind = ScriptItemKind.trigger
    @State private var searchShown = false
    @FocusState private var searching: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scriptsGame) private var game
    @Environment(\.toastStaysForTests) private var noticeStaysForTests
    @Environment(AppEngine.self) private var engine

    init(library: ScriptLibrary, variables: LuaVariables, errors: ErrorConsole, start: [ScriptRoute] = []) {
        self.library = library
        self.variables = variables
        self.errors = errors
        _path = State(initialValue: start)
    }

    private var design: ScriptEditorDesign { engine.settings[AppSetting.scriptEditorDesign] }
    private var searched: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var onePageShows: Bool { design == .onePage && !searched && path.isEmpty }

    // Not on a large phone on its side, which is as wide but low, nor for a trigger made from a line, a screen of its own
    // on Android too: a tap in the library would lose what was picked of the line
    private var roomBeside: Bool {
        width == .regular && height == .regular && design != .onePage && !path.contains(where: \.isTriggerFromLine)
    }
    /// Whether pages open beside the library, as there was room when none was last open: one open stays where it is as
    /// the window is resized, since moving it would make it anew, with what was done in it lost
    @State private var besideKept: Bool?
    private var beside: Bool { besideKept ?? roomBeside }
    /// The pages the library's own open and leave, and those a page opened from it does
    private var inLibrary: Binding<[ScriptRoute]> { beside ? $path.inLibrary : $path }
    private var opened: Binding<[ScriptRoute]> { beside ? $path.besideLibrary : $path }

    var body: some View {
        // Whose appearing and going are the library's, not one layout's as the other takes its place
        ZStack { columns }
            // Here too, so that a notice that shows as the layout changes is neither said again nor shown for longer
            .task(id: library.notices.first) {
                guard let notice = library.notices.first else { return }
                await notices.wait(for: notice)
                guard !Task.isCancelled, !noticeStaysForTests else { return }
                notices.finish(notice)
            }
            .onAppear {
                for kind in ScriptItemKind.allCases { library.ask(kind) }
                openAsDesigned()
            }
            .onChange(of: path) { old, now in
                // Not as the library goes into a folder beside a page open, which would be made again
                if now.last != old.last { openAsDesigned() }
            }
            .onChange(of: [roomBeside, path.besideLibrary.isEmpty], initial: true) {
                if besideKept == nil || path.besideLibrary.isEmpty { besideKept = roomBeside }
            }
            .onChange(of: design) {
                // Picked with a page open beside the library, which One page would have over its list
                guard !path.isEmpty else { return }
                path.leaveLine()
                openAsDesigned()
                if design == .onePage { path = [] }
            }
            .onChange(of: library.notices.last) {
                // Beside the library, or its list, an item stays in reach while its delete can still be undone
                guard beside, case .deleted(let key, _) = library.notices.last else { return }
                path.leaveEach { library.isIn($0, key) }
            }
            .onChange(of: onePageShows) {
                // A search, a page opened over it or another design took its place
                if !onePageShows { onePage.apply(in: library) }
            }
            .onDisappear {
                if design == .onePage, let key = onePage.unfolded { library.applyUnlessItBreaks(key) }
                library.close()
            }
    }

    @ViewBuilder private var columns: some View {
        if beside {
            // Both always, as Android's: an upright iPad would hide the library otherwise. In a window made too narrow
            // for both, the page open, until it closes
            NavigationSplitView(columnVisibility: .constant(.all), preferredCompactColumn: .constant(.detail)) {
                stack
                    .toolbar(removing: .sidebarToggle)
                    .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 420)
            } detail: {
                NavigationStack(path: opened) {
                    withNotices(
                        ContentUnavailableView {
                            Text(.scriptsPick)
                        }
                    )
                    .navigationDestination(for: ScriptRoute.self) { withNotices(page($0), isList: $0.isList).id($0) }
                }
            }
            .navigationSplitViewStyle(.balanced)
        } else {
            stack
        }
    }

    /// A page with the notices at its foot, where they are `shown`. Each page's own, as an inset round the stack lies
    /// over the search field iOS 26 floats at a phone's foot, which then takes a tap meant for Undo (run 51288211091).
    /// Nor round both columns beside each other, where it would lie over the library's own bar, as a split view gives its
    /// columns no room for one; and a page pushed in one may be given none of what is set on its stack, as in
    /// `ofLibrary`. Under them, where there is a `strip`, the game's last lines
    private func withNotices(
        _ page: some View, shown: Bool = true, strip: GameStrip.Place? = nil, isList: Bool = false
    ) -> some View {
        page.safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if shown {
                    notices
                        // At the largest text the field stands higher than the room iOS says it takes
                        .padding(.vertical, 8)
                }
                if let strip { GameStrip(game: game, place: strip) { dismiss() } }
                LuaKeysGap()
            }
        }
        // iOS leaves a list come back to from an item where the keyboard was up the room that it took there. Not a page
        // with an item's fields, as One page's list is too, which is to make room for them as the keyboard comes
        .ignoresSafeArea(isList && !PadConditions.shared.keyboardUp ? .keyboard : [], edges: .bottom)
    }

    private var notices: ScriptNoticeBar { ScriptNoticeBar(library: library, path: $path, beside: beside) }

    /// Whether the search field is at the foot, as iOS 26 has it on a phone; before, it is under the title
    private var searchFloats: Bool {
        if #available(iOS 26, *) { width == .compact } else { false }
    }

    /// Where the library's first page has the game's last lines; Workbench has them over its own bar
    private var strip: GameStrip.Place? {
        guard searched || design != .workbench else { return nil }
        return searchFloats ? .overSearch : .foot
    }

    /// Whether a page opened beside the library covers it, in a window made too narrow for both
    private var libraryCovered: Bool { beside && width == .compact && !path.besideLibrary.isEmpty }

    /// A page of the library's own, told where its rows open theirs. Each by itself: a folder's list, pushed in a split
    /// view's sidebar, is given none of what is set on the stack (run 51209245096), and opened an item over itself
    private func ofLibrary(_ page: some View) -> some View {
        page
            .environment(
                \.scriptBeside,
                beside
                    ? ScriptBeside(shown: path.besideLibrary.first) {
                        // Else the search a result was found with keeps the keyboard, over the item
                        searching = false
                        path.besideLibrary = [$0]
                    } : nil
            )
            // Its keys too
            .disabled(libraryCovered)
    }

    private var stack: some View {
        NavigationStack(path: inLibrary) {
            ofLibrary(withNotices(top, shown: !beside, strip: strip, isList: design != .onePage))
                .barTitle(Text(.scriptsTitle), short: true)
                .searchable(text: $query, isPresented: $searchShown, prompt: Text(.scriptsSearchPrompt))
                .searchFocused($searching)
                .background {
                    // Command-F, as a search field takes it in Apple's apps: a button no one sees, for its key command
                    // alone, and only while this page is on top, so that Variables' own takes it there, beside it too
                    if inLibrary.wrappedValue.isEmpty && path.last != .variables && !libraryCovered {
                        Button {
                            searching = true
                        } label: {
                            Text(.scriptsSearchPrompt).accessibilityIdentifier(AccessibilityIDs.unseenKey)
                        }
                        .keyboardShortcut("f", modifiers: .command)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier(AccessibilityIDs.unseenKey)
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
                        // Not from an item beside the library, whose fields' Escape would close it all
                        .keyboardShortcut(path.isEmpty || !beside ? .cancelAction : nil)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ScriptHelpMenu()
                    }
                }
                .navigationDestination(for: ScriptRoute.self) { route in
                    ofLibrary(
                        withNotices(
                            page(route), shown: !beside, strip: route.isFolder ? .foot : nil, isList: route.isList))
                }
        }
        .background {
            // Command-[, iPadOS's own Back, which of two stacks side by side it gives to the other alone. Unseen, as
            // Command-F's
            if beside, !path.inLibrary.isEmpty, path.besideLibrary.isEmpty {
                Button {
                    // Again, as the key held or pressed twice may come before this button has gone
                    if !path.inLibrary.isEmpty, path.besideLibrary.isEmpty { path.removeLast() }
                } label: {
                    Text(.scriptsBack)
                }
                .keyboardShortcut("[", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var top: some View {
        if searched {
            let open: ((ScriptItemKey, Bool) -> Void)? =
                design == .onePage ? { showOnPage($0, unfoldsFolder: $1) } : nil
            ScriptSearchResults(library: library, query: query, options: $options, open: open)
        } else {
            switch design {
            case .workbench:
                WorkbenchLibrary(library: library, errors: errors, game: game, place: $workbench, path: inLibrary) {
                    dismiss()
                }
            case .onePage:
                OnePageLibrary(library: library, errors: errors, place: $onePage, path: $path)
            case .recipes:
                RecipesLibrary(library: library, errors: errors, kind: $recipesKind, path: inLibrary)
            case .current:
                kinds
            }
        }
    }

    @ViewBuilder
    private func page(_ route: ScriptRoute) -> some View {
        switch route {
        case .folder(let kind, let parent):
            ScriptFolderView(library: library, kind: kind, parent: parent, path: inLibrary, recipes: design == .recipes)
        case .item(let key): itemPage(key)
        case .lua(let key, let line): itemPage(key, line: line)
        case .recipe(let key, let part, let line):
            RecipePartView(library: library, key: key, part: part, path: opened, opensAt: line) { dismiss() }
                .id(route)
        case .variables:
            VariablesView(variables: variables)
        case .errors:
            ErrorConsoleView(errors: errors, library: library, path: opened)
        case .triggerFromLine(let line, let recent):
            TriggerFromLineView(library: library, line: line, recent: recent) { key in
                // The trigger's page takes the maker's place, as on Android: Back from it is not Make again
                if case .triggerFromLine = path.last { path.removeLast() }
                path.append(.item(key))
            }
        }
    }

    @ViewBuilder
    private func itemPage(_ key: ScriptItemKey, line: Int? = nil) -> some View {
        if design == .workbench {
            WorkbenchItemView(library: library, key: key, path: opened, opensAt: line) { dismiss() }
        } else {
            ScriptItemView(library: library, key: key, path: opened, recipes: design == .recipes, opensAt: line) {
                dismiss()
            }
        }
    }

    /// Takes an item opened from the error console, a line of the game's text or the game screen to where the design has
    /// it. One page has no page for an item, which unfolds in the list, and Recipes has the Lua on a page of its own
    private func openAsDesigned() {
        let key: ScriptItemKey
        var line: Int?
        switch path.last {
        case .item(let opened): key = opened
        case .lua(let opened, let at): (key, line) = (opened, at)
        default: return
        }
        // A script may have made it since its kind was listed
        if !library.isListed(key) { library.ask(key.kind) }
        if line != nil {
            // The line is of the Lua that ran: read again, and in a draft of it the line can be another
            library.open(key)
            if library.changesLua(key) {
                line = nil
                path.leaveLine()
            }
        }
        // One that is gone keeps the page that says so, and one whose delete can be undone its own
        guard let item = library.lists[key.kind]?.first(where: { $0.id == key.id }) else {
            path.leaveLine()
            return
        }
        switch design {
        case .onePage:
            path = []
            // A folder too, as its Lua may be what raised the error
            onePage.show(key, in: library, unfoldsFolder: true, line: line)
        case .recipes:
            // A folder's page is the current design's, with its Lua on it
            guard let line, !item.folder else { return }
            path.removeLast()
            path += [.item(key), .recipe(key, .then, line: line)]
        case .current, .workbench: break
        }
    }

    // As what the search found does
    private func showOnPage(_ key: ScriptItemKey, unfoldsFolder: Bool) {
        query = ""
        // Else the field keeps the keyboard over the item, as no page opens over the search
        searchShown = false
        onePage.show(key, in: library, unfoldsFolder: unfoldsFolder)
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
                            .labelStyle(WholeWordsLabelStyle())
                        }
                    }
                    .opensOnReturn()
                }
            }
            ScriptLibraryExtras(errors: errors)
            Section {
                EditorDesignRow()
            }
        }
    }
}

/// Without its icon at the accessibility sizes: a list wraps the words round it there, and breaks a word as short as
/// "Triggers" on a phone, though it fits the row
// SwiftUI's: MudletCore has a LabelStyle of its own, for the scripts' labels
struct WholeWordsLabelStyle: SwiftUI.LabelStyle {
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        if typeSize.isAccessibilitySize { configuration.title } else { Label(configuration) }
    }
}

/// The library's rows for the game's Lua variables and its error console
struct ScriptLibraryExtras: View {
    let errors: ErrorConsole

    var body: some View {
        Section {
            ScriptLink(route: .variables) {
                Label {
                    Text(.scriptsVariables)
                } icon: {
                    Image(systemName: "x.squareroot")
                }
                .labelStyle(WholeWordsLabelStyle())
            }
            .markedBeside(.variables)
            ScriptLink(route: .errors) {
                ErrorConsoleRowLabel(errors: errors)
            }
            .markedBeside(.errors)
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

    /// Where the items in the last of folders are, such as "Triggers › Combat"
    func place(_ folders: [ScriptItemInfo]) -> String {
        ([String(localized: plural)] + folders.map(\.shownName)).joined(separator: " › ")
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
    /// Whether each item is a card of the Recipes design
    var recipes = false
    @State private var adding: ScriptAddRequest?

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
                ScriptRow(
                    library: library, kind: kind, item: item, children: items.children(of: item.id).count,
                    recipe: recipes)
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
                ScriptAddMenu(kind: kind, parent: folder, start: startAdding)
            }
        }
        .background {
            if onTop {
                ScriptAddKeys(kind: kind, parent: folder, start: startAdding)
            }
        }
        .movesScripts(library)
        .scriptAddAlert($adding, library: library) { key, request in
            if recipes {
                path.openRecipe(key, folder: request.folder)
            } else {
                path.append(request.folder ? .folder(kind, key.id) : .item(key))
            }
        }
    }

    private func startAdding(folder: Bool) {
        adding = ScriptAddRequest(kind: kind, parent: parent, folder: folder)
    }
}

/// An item or a folder to add, of kind in parent (0 for the top level), once the player has named it
struct ScriptAddRequest: Identifiable, Hashable {
    let kind: ScriptItemKind
    let parent: Int
    let folder: Bool

    var id: Self { self }
}

/// What a request makes, as the menus and the question for its name call it
enum ScriptNew {
    case item(ScriptItemKind)
    case folder, toolbar, menu

    /// parent is what request adds to, nil for the top level
    init(_ request: ScriptAddRequest, parent: ScriptItemInfo?) {
        if !request.folder {
            self = .item(request.kind)
        } else if request.kind != .button {
            self = .folder
        } else {
            self = ScriptAdds(kind: .button, parent: parent) == .toolbar ? .toolbar : .menu
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .item(.trigger): .scriptsNewTrigger
        case .item(.alias): .scriptsNewAlias
        case .item(.script): .scriptsNewScript
        case .item(.timer): .scriptsNewTimer
        case .item(.key): .scriptsNewKey
        case .item(.button): .scriptsNewButton
        case .folder: .scriptsNewFolder
        case .toolbar: .scriptsNewToolbar
        case .menu: .scriptsNewMenu
        }
    }

    /// What it is named where the player gives no name, as on the desktop. Nil for an alias or a key, which Mudlet then
    /// names by its pattern or its keys as it is saved
    var name: LocalizedStringResource? {
        switch self {
        case .item(.trigger): .scriptsNamedTrigger
        case .item(.script): .scriptsNamedScript
        case .item(.timer): .scriptsNamedTimer
        case .item(.button): .scriptsNamedButton
        case .item(.alias), .item(.key): nil
        case .folder: .scriptsNamedFolder
        case .toolbar: .scriptsNamedToolbar
        case .menu: .scriptsNamedMenu
        }
    }
}

/// What can be added to parent, nil for the top level, among the items of kind, as a menu's buttons; start is given
/// whether a folder is to be added
struct ScriptAddButtons: View {
    let kind: ScriptItemKind
    let parent: ScriptItemInfo?
    let start: (Bool) -> Void

    var body: some View {
        switch ScriptAdds(kind: kind, parent: parent) {
        case .nothing:
            EmptyView()
        case .toolbar:
            Button {
                start(true)
            } label: {
                Label {
                    Text(.scriptsNewToolbar)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        case .itemAndFolder:
            Button {
                start(false)
            } label: {
                Label {
                    Text(.scriptsNewItem)
                } icon: {
                    Image(systemName: kind.symbol)
                }
            }
            Button {
                start(true)
            } label: {
                Label {
                    Text(kind == .button ? LocalizedStringResource.scriptsNewMenu : .scriptsNewFolder)
                } icon: {
                    Image(systemName: "folder.badge.plus")
                }
            }
        }
    }
}

/// The title bar's Add: a menu of what can be added to parent, or its one button where that is a toolbar
struct ScriptAddMenu: View {
    let kind: ScriptItemKind
    let parent: ScriptItemInfo?
    let start: (Bool) -> Void

    var body: some View {
        switch ScriptAdds(kind: kind, parent: parent) {
        case .nothing:
            EmptyView()
        case .toolbar:
            ScriptAddButtons(kind: kind, parent: parent, start: start)
        case .itemAndFolder:
            Menu {
                ScriptAddButtons(kind: kind, parent: parent, start: start)
            } label: {
                Label {
                    Text(.scriptsAdd)
                } icon: {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

/// The title bar's Add on keys of its own, for the page on top alone: a shortcut inside a menu is only there while it
/// is open
struct ScriptAddKeys: View {
    let kind: ScriptItemKind
    let parent: ScriptItemInfo?
    let start: (Bool) -> Void

    var body: some View {
        switch ScriptAdds(kind: kind, parent: parent) {
        case .nothing:
            EmptyView()
        case .toolbar:
            key(.scriptsNewToolbar, .command, folder: true)
        case .itemAndFolder:
            key(.scriptsNewItem, .command, folder: false)
            key(kind == .button ? .scriptsNewMenu : .scriptsNewFolder, [.command, .shift], folder: true)
        }
    }

    private func key(_ title: LocalizedStringResource, _ modifiers: EventModifiers, folder: Bool) -> some View {
        Button {
            start(folder)
        } label: {
            Text(title).accessibilityIdentifier(AccessibilityIDs.unseenKey)
        }
        .keyboardShortcut("n", modifiers: modifiers)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityIdentifier(AccessibilityIDs.unseenKey)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Asks the name of what request adds, by what it is, then adds it; added is given its key. The notice that it was added is
    /// added's to act on, as it goes into a new folder or opens a new item.
    func scriptAddAlert(
        _ request: Binding<ScriptAddRequest?>, library: ScriptLibrary,
        added: @escaping (ScriptItemKey, ScriptAddRequest) -> Void
    ) -> some View {
        modifier(ScriptAddAlert(request: request, library: library, added: added))
    }
}

private struct ScriptAddAlert: ViewModifier {
    @Binding var request: ScriptAddRequest?
    let library: ScriptLibrary
    let added: (ScriptItemKey, ScriptAddRequest) -> Void
    @State private var name = ""
    @Environment(\.dismissSearch) private var dismissSearch

    func body(content: Content) -> some View {
        content
            .staysForAGame(open: request != nil, typed: !name.isEmpty)
            .alert(
                Text(request.map { new($0).title } ?? .scriptsNewItem),
                isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
                presenting: request
            ) { request in
                TextField(text: $name) {
                    Text(new(request).name ?? .scriptsName)
                }
                Button {
                    add(request)
                } label: {
                    Text(.scriptsAdd)
                }
                Button(role: .cancel) {
                } label: {
                    Text(.scriptsCancel)
                }
            }
            .onChange(of: request) {
                if request == nil {
                    // Cleared as it closes, so the next opens empty: one cleared as it opens can show the last name
                    name = ""
                } else {
                    // Left active, a search takes the first tap on Cancel. It has no text to lose: with one its results
                    // are in the library's place, and nothing is added from there
                    dismissSearch()
                }
            }
    }

    private func new(_ request: ScriptAddRequest) -> ScriptNew {
        ScriptNew(request, parent: library.lists[request.kind]?.first { $0.id == request.parent })
    }

    private func add(_ request: ScriptAddRequest) {
        var name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty, let given = new(request).name { name = String(localized: given) }
        guard let key = library.add(request.kind, parent: request.parent, folder: request.folder, name: name) else {
            return
        }
        library.shown(.added(key, folder: request.folder))
        added(key, request)
    }
}

/// An item's row: its name, what it matches or sends, the one thing most worth saying of it, and its switch. A tap goes
/// into what holds items and opens the rest, or does what the page around it says; a touch held opens a menu that
/// switches, moves and deletes it. VoiceOver reads it as one, with the switch as its value and the moves as actions.
struct ScriptRow: View {
    let library: ScriptLibrary
    let kind: ScriptItemKind
    let item: ScriptItemInfo
    let children: Int
    /// Whether it says what was wrong with its Lua as it was last applied, in place of its status
    var saysLuaProblem = false
    /// Whether it says in words when the item runs and what it does, as a card of the Recipes design
    var recipe = false
    /// Whether the page lists folders apart from items, over which alone the item then steps
    var alike = false
    /// Where a search of text found it, the row then one of its results, which has no moves
    var found: (result: ScriptSearchResult, text: String)?
    /// What a tap does in place of opening a page
    var onTap: (() -> Void)?
    @Environment(\.scriptMoveTo) private var moveTo

    private var key: ScriptItemKey { ScriptItemKey(kind, item.id) }
    private var moves: ScriptMoves? {
        found == nil ? ScriptMoves(library: library, key: key, alike: alike) : nil
    }

    private var name: Text { Text(verbatim: item.shownName) }

    var body: some View {
        ScriptRowLayout {
            Group {
                if let onTap {
                    Button(action: onTap) {
                        label
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(ReachedByKeys())
                    .buttonStyle(.plain)
                } else {
                    ScriptLink(route: opensItems ? .folder(kind, item.id) : .item(key)) {
                        label
                    }
                }
            }
            .scriptMoveActions(moves)
        } controls: {
            Toggle(isOn: Binding(get: { item.enabled }, set: { library.enable(key, $0) })) {
                name
            }
            .labelsHidden()
        }
        .markedBeside(.item(key))
        .swipeActions {
            if !item.pinned {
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
            if let moves {
                ScriptMoveButtons(moves: moves) { moveTo?(key) }
            }
            if !item.pinned {
                deleteButton
            }
        }
    }

    // One a search found by more than its name opens the page that has the text
    private var opensItems: Bool {
        guard item.holdsItems(children: children) else { return false }
        guard let found else { return true }
        return found.result.places.isEmpty && searchMatches(found.text, [item.name])
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: item.folder ? "folder" : kind.symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                name
                if let found {
                    Text(verbatim: kind.place(found.result.folders)).font(.footnote)
                }
                if recipe && !item.folder {
                    RecipeCardText(library: library, key: key)
                } else if !item.summary.isEmpty {
                    // In the primary colour, as the status under it
                    Text(verbatim: item.summary)
                        .font(.footnote.monospaced())
                        .lineLimit(2)
                }
                ScriptRowStatus(
                    library: library, key: key, item: item, children: children, saysLuaProblem: saysLuaProblem)
                if let found { ScriptFoundPlaces(result: found.result, text: found.text) }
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
}

/// A row's label with its menu and switch beside it, or under it at the accessibility text sizes, where they leave a
/// name a letter's width: an iPad's library is narrow beside an item
struct ScriptRowLayout<Label: View, Controls: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let controls: Controls
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            label
            HStack { controls }
        }
    }
}

/// The lines under an item's name: that it has a draft, and the one thing most worth saying of it, but that it is off
/// where the row's switch says so alone
struct ScriptRowStatus: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    let item: ScriptItemInfo
    let children: Int
    var saysOff = true
    var saysHolds = true
    /// Whether what is wrong with the item's Lua is said in place of the rest
    var saysLuaProblem = false

    var body: some View {
        if library.drafts[key] != nil {
            Text(.scriptsRowDraft).font(.footnote).foregroundStyle(Color.warningText)
        }
        if saysLuaProblem, let problem = library.luaProblem(key) {
            ScriptItemNotice(problem: problem).font(.footnote)
        } else {
            status
        }
    }

    // The plain lines in the primary colour: the secondary grey, at the footnote's size, falls short of the contrast
    // the accessibility audit asks
    @ViewBuilder private var status: some View {
        switch item.rowStatus(children: children) {
        case .notRunning(let error):
            Text(library.savedLuaProblem(key)?.words ?? .scriptsRowError(error))
                .font(.footnote)
                .foregroundStyle(Color.errorText)
        case .holds(let count):
            if saysHolds {
                Text(.scriptsRowHolds(count)).font(.footnote)
            }
        case .off:
            if saysOff {
                Text(.scriptsRowOff).font(.footnote)
            }
        case .idle:
            Text(.scriptsRowIdle).font(.footnote)
        case .fromPackage(let name):
            Text(.scriptsRowPackage(name)).font(.footnote)
        case nil:
            EmptyView()
        }
    }
}

/// What an item named name is called: "(no name)" or the like for an empty one
func shownScriptName(_ name: String) -> String { name.isEmpty ? String(localized: .scriptsUnnamed) : name }

extension ScriptItemInfo {
    var shownName: String { shownScriptName(name) }
}

/// The first places a search of text found it in an item, each what it is in and its text with what matched marked, then
/// how many more there are
private struct ScriptFoundPlaces: View {
    let result: ScriptSearchResult
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let shown = 3

    var body: some View {
        ForEach(Array(result.places.prefix(Self.shown).enumerated()), id: \.offset) { _, place in
            Text(label(place))
                .font(.footnote.bold())
                .padding(.top, 2)
            Text(marked(place))
                .font(.footnote.monospaced())
                // As few letters fit on a line then, what matched would be past the second
                .lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
        }
        if result.places.count > Self.shown {
            Text(.scriptsSearchMorePlaces(result.places.count - Self.shown)).font(.footnote)
        }
    }

    private func marked(_ place: ScriptSearchMatch) -> AttributedString {
        let parts = place.parts(length: text.utf16.count)
        var found = AttributedString(parts.found)
        found.backgroundColor = Color.accentColor.opacity(0.25)
        return AttributedString(parts.before) + found + AttributedString(parts.after)
    }

    /// As the desktop editor's results name it, lines and patterns counted from 1
    private func label(_ place: ScriptSearchMatch) -> LocalizedStringResource {
        switch place.field {
        case .name: .scriptsName
        case .command: .scriptsCommand
        case .commandDown: .scriptsButtonDown
        case .commandUp: .scriptsButtonUp
        case .pattern: result.kind == .trigger ? .scriptsPatternNumber(place.index + 1) : .scriptsAliasPattern
        case .event: .scriptsPlaceEvent(place.index + 1)
        case .css: .scriptsPlaceStyleSheet(place.index + 1)
        case .lua: .scriptsPlaceLua(place.index + 1)
        }
    }
}

/// What a search finds in every kind, with the folders each is in and, from the engine, where else the text is
struct ScriptSearchResults: View {
    let library: ScriptLibrary
    let query: String
    @Binding var options: ScriptSearchOptions
    /// What a tap on a result does in place of opening its page: whether the text is in more of it than its name
    var open: ((ScriptItemKey, Bool) -> Void)?
    /// Whether the last search answered found nothing: still so while the next is under way, or the switches would jump at
    /// each letter
    @State private var foundNothing = false
    /// What that search was
    @State private var searched: [String]?
    private var asked: [String] { [query, String(options.caseSensitive), String(options.wholeWord)] }

    var body: some View {
        let results = searchScripts(query, lists: library.lists, options: options, found: library.found)
        List {
            // A row, not over the list, whose switches it would cover where there is little room, and before them, or the
            // keyboard would hide it there
            if foundNothing, results.isEmpty, let searched = searched?.first {
                Section {
                    ContentUnavailableView.search(text: searched)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                Toggle(isOn: $options.caseSensitive) {
                    Text(.scriptsSearchMatchCase)
                }
                Toggle(isOn: $options.wholeWord) {
                    Text(.scriptsSearchWholeWords)
                }
            }
            Section {
                if let answer = library.found, answer.stoppedShort(of: query, options: options) {
                    Text(.scriptsSearchMore(answer.search.matches.count))
                }
                // By its key, as the item itself changes with its switch
                ForEach(results, id: \.key) { result in
                    ScriptRow(
                        library: library, kind: result.kind, item: result.item,
                        children: library.lists[result.kind]?.children(of: result.item.id).count ?? 0,
                        found: (result, query), onTap: open.map { open in { open(result.key, !result.places.isEmpty) } }
                    )
                }
            }
        }
        .task(id: asked) {
            // Typing goes on: the engine is asked once it pauses
            try? await Task.sleep(for: .milliseconds(300))
            await library.engine.untilFree()
            guard !Task.isCancelled else { return }
            library.search(query, options: options)
            searched = asked
            foundNothing =
                searchScripts(query, lists: library.lists, options: options, found: library.found).isEmpty
        }
        .onChange(of: results.isEmpty) { _, empty in
            // What it found may be deleted since, too
            foundNothing = empty && searched == asked
        }
    }
}

/// The library's notices, one at a time, over its foot: an apply or a delete with its Undo, where an item went, and
/// what the engine refused, with why. VoiceOver says each as it shows.
struct ScriptNoticeBar: View {
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]
    /// Whether the pages opened are beside the library
    let beside: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let notice = library.notices.first {
            Group {
                if typeSize.isAccessibilitySize {
                    ViewThatFits(in: .horizontal) {
                        besideWords(notice)
                        // Beside the buttons there, the words and Undo would each be broken within a word
                        VStack(alignment: .trailing) {
                            words(notice)
                            ViewThatFits(in: .horizontal) {
                                HStack { buttons(notice) }
                                // Undo is a long word in some languages
                                VStack(alignment: .trailing) { buttons(notice) }
                            }
                        }
                    }
                } else {
                    besideWords(notice)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal)
        }
    }

    private func besideWords(_ notice: ScriptNotice) -> some View {
        HStack {
            words(notice)
            buttons(notice)
        }
    }

    private func words(_ notice: ScriptNotice) -> some View {
        Text(message(notice))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func buttons(_ notice: ScriptNotice) -> some View {
        if let undo = undo(notice) {
            Button {
                undo()
                library.shown(notice)
            } label: {
                Text(.scriptsUndo)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
        }
        Button {
            finish(notice)
        } label: {
            Image(systemName: "xmark")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityLabel(Text(.scriptsDismiss))
        }
    }

    /// Says notice and waits for as long as it shows
    func wait(for notice: ScriptNotice) async {
        AccessibilityNotification.Announcement(announcement(notice)).post()
        try? await Task.sleep(for: .seconds(8))
        await library.engine.untilFree()
    }

    private func message(_ notice: ScriptNotice) -> LocalizedStringResource {
        switch notice {
        case .applied(let item, _, let problem?):
            // Here too, as the page says it over the code, which can be scrolled away
            problem.line > 0
                ? .scriptsNoticeAppliedMistakeAt(item.name, problem.line) : .scriptsNoticeAppliedMistake(item.name)
        case .applied(let item, _, nil):
            // As it is now, as the player may switch it on while this shows
            library.saved[item.key]?.enabled ?? item.enabled
                ? .scriptsNoticeApplied(item.name) : .scriptsNoticeAppliedOff(item.name)
        case .added(let key, _): .scriptsNoticeAdded(library.saved[key]?.name ?? "")
        case .moved(let name, let into, let place): moved(shownScriptName(name), into.map(shownScriptName), place)
        case .deleted(_, let name): .scriptsNoticeDeleted(name)
        case .refused(let refusal): .scriptsNoticeRefused(refusal.reason)
        }
    }

    private func moved(_ name: String, _ into: String?, _ place: ScriptPlace?) -> LocalizedStringResource {
        switch (into, place) {
        case (let into?, let place?): .scriptsNoticeStepped(name, place.number, place.count, into)
        case (nil, let place?): .scriptsNoticeSteppedTop(name, place.number, place.count)
        case (let into?, nil): .scriptsNoticeMoved(name, into)
        case (nil, nil): .scriptsNoticeMovedTop(name)
        }
    }

    /// What VoiceOver says of notice: for an apply whose Lua has a mistake, what Lua says of it too, as the page shows it
    /// only above the code
    private func announcement(_ notice: ScriptNotice) -> String {
        let said = String(localized: message(notice))
        guard case .applied(_, _, let problem?) = notice else { return said }
        return said + ": " + problem.message
    }

    private func undo(_ notice: ScriptNotice) -> (() -> Void)? {
        switch notice {
        case .applied(_, let previous, _): { library.undo(previous) }
        case .deleted(let key, _): { library.keep(key) }
        default: nil
        }
    }

    func finish(_ notice: ScriptNotice) {
        if case .deleted(let key, _) = notice {
            // Before the delete, while the library still knows what was in it
            if beside {
                path.leaveEach { library.isIn($0, key) }
            } else {
                path.leave { library.isIn($0, key) }
            }
            library.commitDelete(key)
        }
        library.shown(notice)
    }
}
