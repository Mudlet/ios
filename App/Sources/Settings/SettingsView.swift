import MudletCore
import SwiftUI

/// The settings: each open game's pages, then those of what games added in the app start with ("New games"), then
/// the app's own. A search lists every row it finds with where it lives: a switch turns where it is found, any other
/// opens its page at it. Command-F goes to the search. At compact width it is meant to be pushed on a
/// `NavigationStack`; at regular width the pages are a sidebar beside the page chosen, and `close`, if given, puts it
/// away. `settingsScreen` presents it either way.
struct SettingsView: View {
    let settings: AppSettings
    let games: [ProfileSettings]
    let close: (() -> Void)?

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var selection: SettingsDestination?
    @FocusState private var searchFocused: Bool

    init(settings: AppSettings, games: [ProfileSettings] = [], close: (() -> Void)? = nil) {
        self.settings = settings
        self.games = games
        self.close = close
    }

    var body: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                pages(selection: $selection)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            if let close = close {
                                Button(action: close) {
                                    Text(.close)
                                }
                                .keyboardShortcut(.cancelAction)
                            }
                        }
                    }
            } detail: {
                NavigationStack {
                    if let selection = selection {
                        page(selection)
                            .id(selection)
                    }
                }
            }
            .onAppear {
                if selection == nil {
                    selection = sections.first.flatMap { section in
                        section.pages.first.map { SettingsDestination(section: section.id, page: $0) }
                    }
                }
            }
        } else {
            pages(selection: nil)
                .navigationDestination(for: SettingsDestination.self) { destination in
                    page(destination)
                }
        }
    }

    private func pages(selection: Binding<SettingsDestination?>?) -> some View {
        List(selection: selection) {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.pages) { page in
                            PageLink(page: page, section: section)
                        }
                    } header: {
                        section.title
                    }
                }
            } else {
                SearchResults(query: query, sections: sections)
            }
        }
        .navigationTitle(Text(.settingsTitle))
        .searchable(text: $query, prompt: Text(.settingsSearch))
        .searchFocused($searchFocused)
        .background {
            // A keyboard shortcut needs a control to hang on; this one is not seen, and VoiceOver has the field
            Button {
                searchFocused = true
            } label: {
                Text(.settingsSearch)
            }
            .keyboardShortcut("f", modifiers: .command)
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
        games.map { HubSection(owner: $0, gameName: $0.name, forGame: true) }
            + [
                HubSection(owner: settings, gameName: nil, forGame: true),
                HubSection(owner: settings, gameName: nil, forGame: false),
            ]
    }
}

/// A page of a section, and the row on it a search found, if one did.
private struct SettingsDestination: Hashable {
    let section: String
    let page: SettingsPage
    var highlight: String?
}

/// A section of the list of pages: a game's pages, or, for the app's values, those of "New games" (`forGame`) or of
/// the app's own.
private struct HubSection: Identifiable {
    let owner: any SettingsOwner
    let gameName: String?
    let forGame: Bool

    var id: String { gameName.map { "game:" + $0 } ?? (forGame ? "new" : "app") }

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

    var body: some View {
        NavigationLink(value: SettingsDestination(section: section.id, page: page)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SettingsText.title(page))
                    Text(SettingsText.summary(page))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: SettingsText.symbol(page))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a search found: each row whose label, hint, keywords, options, page or place has every word of it.
private struct SearchResults: View {
    let query: String
    let sections: [HubSection]

    var body: some View {
        let found: [SearchResult] = sections.flatMap { section in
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
        if found.isEmpty {
            Text(.settingsSearchNone(query.trimmingCharacters(in: .whitespaces)))
                .foregroundStyle(.secondary)
        } else {
            ForEach(found) { result in
                ResultRow(result: result)
            }
        }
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
    @State private var refusal: EngineRefusal?
    // Read in the body, so the switch redraws with the value kept even when a refusal says what the last one did
    @State private var refusals = 0

    init(result: SearchResult) {
        self.result = result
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
    /// Opens the settings while `isPresented`: pushed on the `NavigationStack` this is in at compact width, or over the
    /// whole screen at regular width, where they have a sidebar of their own, which a pushed split view cannot.
    func settingsScreen(isPresented: Binding<Bool>, settings: AppSettings) -> some View {
        modifier(SettingsPresentation(isPresented: isPresented, settings: settings))
    }
}

private struct SettingsPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let settings: AppSettings

    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        let split = sizeClass == .regular
        content
            .navigationDestination(
                isPresented: Binding(get: { isPresented && !split }, set: { isPresented = $0 })
            ) {
                SettingsView(settings: settings)
            }
            .fullScreenCover(isPresented: Binding(get: { isPresented && split }, set: { isPresented = $0 })) {
                SettingsView(settings: settings, close: { isPresented = false })
            }
    }
}

#Preview {
    NavigationStack {
        SettingsView(settings: AppSettings(store: MemorySettingsStore()))
    }
}
