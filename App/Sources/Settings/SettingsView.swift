import MudletCore
import SwiftUI

/// The settings: each open game's pages, then those of what games added in the app start with ("New games"), then the
/// app's own. A search lists every row it finds with where it lives: a switch turns where it is found, any other opens
/// its page at it. It looks in every section, or the one picked over the results. Command-F goes to the search. At
/// compact width the pages are pushed on a stack of its own; at regular width they are a sidebar beside the page
/// chosen. The page chosen and the search outlive a change of width. `close`, in a toolbar whatever the width, and
/// Escape put it away. `settingsScreen` presents it: from the profile list with every open game's pages; opened from a
/// game, it has that game's pages and the app's own, without "New games", as Android's opened from a game, and may open
/// at a page's row. A change to one of `games` that Mudlet reads as it connects, while it is connected, is said in a
/// toast (`nextConnectionNotice`).
struct SettingsView: View {
    let settings: AppSettings
    /// Those open as the settings were: one that opens or closes under them neither moves the page shown to another
    /// owner nor empties it
    @State private var games: [ProfileSettings]
    let newGames: Bool
    let close: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    /// The section the search looks in, nil for all
    @State private var searched: String?
    @State private var navigation: SettingsNavigation
    @FocusState private var searchFocused: Bool

    init(
        settings: AppSettings, games: [ProfileSettings] = [], newGames: Bool = true,
        opening: SettingsDestination? = nil, close: @escaping () -> Void
    ) {
        self.settings = settings
        _games = State(initialValue: games)
        self.newGames = newGames
        self.close = close
        _navigation = State(initialValue: SettingsNavigation(opening: opening))
    }

    var body: some View {
        // Over every page and the search, whichever game's setting it was, as Android's settings screen
        content
            .nextConnectionNotice(games)
            // For the switches a search finds; a page reads its own again as it appears
            .onAppear(perform: reread)
    }

    private func reread() { sections.forEach { $0.owner.reread() } }

    @ViewBuilder private var content: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                pages(selection: selection)
            } detail: {
                NavigationStack {
                    Group {
                        if let shown = navigation.selection(default: firstPage) {
                            page(shown)
                                .id(shown)
                        }
                    }
                    // On the detail, always on screen, where the sidebar may be hidden
                    .toolbar { closeItem }
                }
            }
        } else {
            NavigationStack(path: $navigation.path) {
                pages(selection: nil)
                    .toolbar { closeItem }
                    .navigationDestination(for: SettingsDestination.self) { destination in
                        page(destination)
                            .toolbar { closeItem }
                    }
            }
        }
    }

    private var closeItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: close) {
                Text(.close)
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var selection: Binding<SettingsDestination?> {
        Binding(
            get: { navigation.selection(default: firstPage) },
            set: { navigation.select($0) })
    }

    private var firstPage: SettingsDestination? {
        sections.first.flatMap { section in
            section.pages.first.map { SettingsDestination(section: section.id, page: $0) }
        }
    }

    private func pages(selection: Binding<SettingsDestination?>?) -> some View {
        List(selection: selection) {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.pages) { page in
                            PageLink(page: page, section: section, pushes: selection == nil)
                        }
                    } header: {
                        section.title.sectionHeading()
                    }
                }
            } else {
                SearchResults(
                    query: query, sections: sections, section: $searched, pushes: selection == nil, reread: reread)
            }
        }
        .accessibilityIdentifier(AccessibilityIDs.settingsPages)
        .navigationTitle(Text(.settingsTitle))
        // In a sidebar the system's own choice hides the field until the list is pulled down, with nothing to say so
        .searchable(
            text: $query,
            placement: sizeClass == .regular ? .navigationBarDrawer(displayMode: .always) : .automatic,
            prompt: Text(.settingsSearch)
        )
        .searchFocused($searchFocused)
        // The next search looks everywhere, as what this one was held to does not show until something is typed
        .onChange(of: query) {
            if query.trimmingCharacters(in: .whitespaces).isEmpty { searched = nil }
        }
        .background {
            // A keyboard shortcut needs a control to hang on; this one is not seen, and VoiceOver has the field
            Button {
                searchFocused = true
            } label: {
                Text(.settingsSearch)
            }
            .keyboardShortcut("f", modifiers: .command)
            // Of no size, as an accessibility audit takes its words for text over the row in front of it
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func page(_ destination: SettingsDestination) -> some View {
        if let section = sections.first(where: { $0.id == destination.section }) {
            SettingsPageView(page: destination.page, owner: section.owner, highlight: destination.highlight)
        }
    }

    private var sections: [HubSection] {
        var sections = games.map { HubSection(owner: $0, gameName: $0.name, forGame: true) }
        if newGames {
            sections.append(HubSection(owner: settings, gameName: nil, forGame: true))
        }
        sections.append(HubSection(owner: settings, gameName: nil, forGame: false))
        return sections
    }
}

/// A page of a section, and the row on it a search found, if one did.
struct SettingsDestination: Hashable {
    let section: String
    let page: SettingsPage
    var highlight: String?
}

extension SettingsDestination {
    /// The open game `game`'s own settings, at `row` on its page
    init(game: String, row: SettingsRow) {
        self.init(section: Self.gameSection(game), page: row.page, highlight: row.id)
    }

    static func gameSection(_ game: String) -> String { "game:" + game }
}

/// Where the settings are, kept whatever the width: the pages pushed at compact width, the last of them the page
/// chosen beside the sidebar at regular width. With none pushed, regular width shows its first page without pushing
/// it, so that narrowing the window shows the list.
struct SettingsNavigation: Equatable {
    var path: [SettingsDestination]

    /// Opened at `opening`, pushed over the list of pages, so Back goes to the list
    init(opening: SettingsDestination? = nil) {
        path = opening.map { [$0] } ?? []
    }

    func selection(default first: SettingsDestination?) -> SettingsDestination? {
        path.last ?? first
    }

    mutating func select(_ destination: SettingsDestination?) {
        path = destination.map { [$0] } ?? []
    }
}

/// A section of the list of pages: a game's pages, or, for the app's values, those of "New games" (`forGame`) or of
/// the app's own.
private struct HubSection: Identifiable {
    let owner: any SettingsOwner
    let gameName: String?
    let forGame: Bool

    var id: String { gameName.map(SettingsDestination.gameSection) ?? (forGame ? "new" : "app") }

    var pages: [SettingsPage] {
        if gameName != nil { return SettingsPage.gamePages }
        return forGame ? SettingsPage.newGamePages : SettingsPage.appPages
    }

    @MainActor @ViewBuilder var title: some View {
        if let name = gameName {
            Text(verbatim: name)
        } else if forGame {
            Text(.settingsNewGames)
        } else {
            Text(.settingsApp)
        }
    }

    /// Where a row search found lives, before its page's title.
    var place: String {
        if let name = gameName { return name }
        return String(localized: forGame ? LocalizedStringResource.settingsNewGames : .settingsAppPlace)
    }
}

/// A page in the list: its symbol, its title and what it holds, which VoiceOver reads as one.
private struct PageLink: View {
    let page: SettingsPage
    let section: HubSection
    /// Over the list rather than beside it. Not by the size class here, which is the sidebar's
    let pushes: Bool

    var body: some View {
        NavigationLink(value: SettingsDestination(section: section.id, page: page)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SettingsText.title(page))
                    Text(SettingsText.summary(page))
                        .font(.subheadline)
                }
            } icon: {
                Image(systemName: SettingsText.symbol(page))
            }
            .labelStyle(WholeWordsLabelStyle())
        }
        // A page beside the list may change as the arrows go down it; one pushed over it takes the list away
        .opensOnReturn(pushes)
        .accessibilityElement(children: .combine)
    }
}

/// What a search found: each row whose label, hint, keywords, options, page or place has every word of it.
private struct SearchResults: View {
    let query: String
    let sections: [HubSection]
    /// The one looked in, nil for all
    @Binding var section: String?
    /// As `PageLink`'s
    let pushes: Bool
    let reread: () -> Void

    var body: some View {
        let searched = sections.filter { section == nil || $0.id == section }
        let found: [SearchResult] = searched.flatMap { section in
            section.pages.flatMap { page in
                page.rows(inGame: section.gameName != nil)
                    .filter { row in
                        if case .action(let action) = row.kind, !section.owner.offers(action) { return false }
                        return row.isShown(with: section.owner)
                            && SettingsSearch.matches(query, SettingsSearch.texts(of: row) + [section.place])
                    }
                    .map { SearchResult(section: section, row: $0) }
            }
        }
        Group {
            // A menu, as Android's chips would be out of sight past the first games
            Picker(selection: $section) {
                Text(.settingsSearchAll).tag(String?.none)
                ForEach(sections) { section in
                    Text(verbatim: section.place).tag(String?.some(section.id))
                }
            } label: {
                Text(.settingsSearchIn)
            }
            // The system's grey for what a menu is set to falls short of the contrast the audit asks
            .tint(.primary)
            if found.isEmpty {
                Text(.settingsSearchNone(query.trimmingCharacters(in: .whitespaces)))
            } else {
                ForEach(found) { result in
                    ResultRow(result: result, reread: reread)
                        .opensOnReturn(pushes)
                }
            }
        }
        // A page of one game's may have changed what Mudlet keeps for them all
        .onAppear(perform: reread)
    }
}

private struct SearchResult: Identifiable {
    let section: HubSection
    let row: SettingsRow

    var id: String { section.id + "/" + row.id }
}

/// A row search found, under where it lives: a switch to turn there, or a link to its page.
private struct ResultRow: View {
    let result: SearchResult
    /// Reads every section's values again
    let reread: () -> Void
    @State private var refusal: EngineRefusal?
    // Read in the body, so the switch redraws with the value kept even when a refusal says what the last one did
    @State private var refusals = 0

    init(result: SearchResult, reread: @escaping () -> Void) {
        self.result = result
        self.reread = reread
    }

    var body: some View {
        let owner = result.section.owner
        let row = result.row
        let _ = refusals
        if case .toggle(let setting) = row.kind {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: SettingsBinding.value(setting, of: owner, refused: refuse)) {
                    VStack(alignment: .leading, spacing: 2) {
                        crumb
                        SettingsRowLabel(row: row)
                    }
                }
                .settingsHint(row)
                // Mudlet keeps it for every game at once, and each open game's switch is found
                .onChange(of: owner.value(setting)) { if row.page.sharedByGames { reread() } }
                if let refusal = refusal {
                    // The engine's words, not the app's
                    Text(verbatim: refusal.reason)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        } else {
            NavigationLink(value: SettingsDestination(section: result.section.id, page: row.page, highlight: row.id)) {
                VStack(alignment: .leading, spacing: 2) {
                    crumb
                    SettingsRowLabel(row: row)
                }
            }
        }
    }

    private var crumb: some View {
        Text(.settingsBreadcrumb(result.section.place, String(localized: SettingsText.title(result.row.page))))
            .font(.caption)
            .foregroundStyle(.tint)
    }

    private func refuse(_ refusal: EngineRefusal) {
        self.refusal = refusal
        refusals += 1
        AccessibilityNotification.Announcement(refusal.reason).post()
    }
}

extension View {
    /// Opens the settings over the whole screen while `isPresented`, whatever the width: they adapt to it inside, and
    /// a size class change neither closes them nor starts them again. Not a sheet, whose iPad form sheet is compact.
    /// They are those of `games`, of "New games" unless `newGames` is false, and the app's; with `opening`, they open at
    /// that row. `up` is told as they come up and as they have gone.
    func settingsScreen(
        isPresented: Binding<Bool>, settings: AppSettings, games: [ProfileSettings], newGames: Bool = true,
        opening: SettingsDestination? = nil, up: @escaping (Bool) -> Void = { _ in }
    ) -> some View {
        fullScreenCover(isPresented: isPresented) {
            SettingsView(
                settings: settings, games: games, newGames: newGames, opening: opening,
                close: { isPresented.wrappedValue = false }
            )
            .tellsWhetherUp(up)
        }
    }
}

#Preview {
    SettingsView(settings: AppSettings(store: MemorySettingsStore()), close: {})
}
