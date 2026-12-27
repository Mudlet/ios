import MudletCore
import SwiftUI

/// The Recipes design's library (Android's RecipesLibrary): a kind's items as cards, each saying in words when its item
/// runs and what it does then. A bar of buttons picks the kind and a folder opens as a page of its own, where Android
/// has both in a drawer.
struct RecipesLibrary: View {
    let library: ScriptLibrary
    let errors: ErrorConsole
    @Binding var kind: ScriptItemKind
    @Binding var path: [ScriptRoute]
    @State private var adding: ScriptAddRequest?

    var body: some View {
        let items = library.lists[kind]
        List {
            ScriptLibraryExtras(errors: errors)
            Section {
                ScriptKindBar(
                    kind: Binding(get: { kind }, set: { if let picked = $0 { kind = picked } }), lists: library.lists
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let reason = library.unlisted[kind] {
                Section { Text(verbatim: reason) }
            }
            if let items {
                if items.isEmpty {
                    Section { Text(.scriptsFolderEmpty) }
                }
                ForEach(items.children(of: 0), id: \.id) { item in
                    // A card of its own
                    Section {
                        ScriptRow(
                            library: library, kind: kind, item: item, children: items.children(of: item.id).count,
                            recipe: true)
                    }
                }
            }
            Section {
                EditorDesignRow()
            }
        }
        .listSectionSpacing(.compact)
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
        .scriptAddAlert($adding, library: library) { key, request in path.openRecipe(key, folder: request.folder) }
    }

    private func startAdding(folder: Bool) {
        adding = ScriptAddRequest(kind: kind, parent: 0, folder: folder)
    }
}

extension [ScriptRoute] {
    /// Opens what was just added: a folder's list, or an item's overview with its first part over it, which leads
    /// through the rest
    mutating func openRecipe(_ key: ScriptItemKey, folder: Bool) {
        if folder {
            append(.folder(key.kind, key.id))
        } else {
            append(.item(key))
            append(.recipe(key, .when, line: nil))
        }
    }
}

/// When item runs and what it does then, in words, as its card says it. It reads the item's fields as it
/// appears, as the list has only its name and the game's scripts may have changed it since.
struct RecipeCardText: View {
    let library: ScriptLibrary
    let key: ScriptItemKey

    var body: some View {
        // A stack, as a Group would give each of what is in it the asking
        VStack(alignment: .leading, spacing: 0) {
            if let item = library.item(key) {
                RecipeLines(title: .recipesWhen, lines: RecipeCard.when(item).map(\.words))
                RecipeLines(title: .recipesThen, lines: RecipeCard.then(item).map(\.words))
            } else {
                // Something to appear, for the asking
                Color.clear.frame(height: 1)
            }
        }
        .task(id: key) {
            // The cards come as the list scrolls, which is not to wait for a map file
            await library.engine.untilFree()
            if !Task.isCancelled { library.open(key) }
        }
    }
}

private struct RecipeLines: View {
    let title: LocalizedStringResource
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.bold())
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(.subheadline)
            }
        }
        .padding(.top, 4)
    }
}

/// An item's overview, on the current editor's page: its switch, then a card for each of its parts, which opens the
/// page that changes it
struct RecipeOverview: View {
    let library: ScriptLibrary
    let item: ScriptItem

    var body: some View {
        let code = RecipeCard.code(item)
        Section {
            ScriptItemSwitch(library: library, item: item)
        }
        part(.when, RecipeCard.when(item).map(\.words))
        part(.then, RecipeCard.then(item).map(\.words), code: code.lines, more: code.more)
        part(.more, [shownScriptName(item.name)] + RecipeCard.options(item).map { String(localized: $0.words) })
    }

    private func part(_ part: RecipePart, _ lines: [String], code: [String] = [], more: Int = 0) -> some View {
        Section {
            NavigationLink(value: ScriptRoute.recipe(item.key, part, line: nil)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(part.title).font(.headline)
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                    }
                    if !code.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: code.joined(separator: "\n")).font(.footnote.monospaced())
                            if more > 0 { Text(.recipesMoreLines(more)).font(.footnote) }
                        }
                        // Lua's in every language
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.systemGroupedBackground), in: .rect(cornerRadius: 8))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text(.recipesChange))
            }
            .opensOnReturn()
        }
    }
}

/// One part of an item on a page of its own: which part it is and what it is for, its fields, and Next, which goes to
/// the part after it and from the last back to the overview. What is changed is the item's draft, which Apply saves, here
/// or on the overview.
struct RecipePartView: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    let part: RecipePart
    @Binding var path: [ScriptRoute]
    /// The Lua's line the page opened to go to, nil where it opened for the part
    let opensAt: Int?
    let toGame: () -> Void
    @State private var line: Int?
    @State private var asked = false

    var body: some View {
        Form {
            if let item = library.item(key) {
                let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
                // The saved item's: a draft keeps the error there was when it began
                if let error = library.saved[key]?.error, !error.isEmpty {
                    Section { ScriptItemNotice(error: error) }
                }
                if part != .then, let problem = library.luaProblem(key) {
                    Section { ScriptItemNotice(problem: problem) { turn(to: .then, line: $0) } }
                }
                // First where the page opened for a line of it, as a list makes no row still below the screen
                if part == .then && opensAt != nil { lua(binding.script) }
                Section {
                    Text(part.explanation(of: item))
                } header: {
                    Text(.recipesPart(part.rawValue + 1, RecipePart.allCases.count)).sectionHeading()
                }
                if part == .more { ScriptNameField(name: binding.name) }
                ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [], only: part)
                if part == .then && opensAt == nil { lua(binding.script) }
                Section {
                    Button(action: goOn) {
                        Text(next)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else if let reason = library.unopened[key] {
                Text(verbatim: reason)
            }
        }
        .barTitle(Text(part.title))
        // The system's, held, also goes past the overview, which asks what to do with what is not applied
        .navigationBarBackButtonHidden(library.drafts[key] != nil)
        .toolbar {
            if library.drafts[key] != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        turn(to: nil)
                    } label: {
                        Text(.scriptsBack)
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    library.apply(key)
                } label: {
                    Text(.scriptsApply)
                }
                .disabled(library.drafts[key] == nil)
                .keyboardShortcut("s", modifiers: .command)
            }
            ToolbarItem(placement: .secondaryAction) { BackToGameButton(toGame: toGame) }
        }
        .onAppear {
            // As the overview does: opened together with it, that page has not appeared
            library.open(key)
            if !asked { line = opensAt }
            asked = true
        }
    }

    private func lua(_ code: Binding<String>) -> some View {
        LuaField(code: code, problem: library.luaProblem(key), line: $line)
    }

    private var next: LocalizedStringResource {
        if let next = part.next { .recipesNext(String(localized: next.title)) } else { .recipesFinish }
    }

    private func goOn() { turn(to: part.next) }

    // The part gone to takes this page's place, so that Back goes to the overview from each
    private func turn(to next: RecipePart?, line: Int? = nil) {
        // A second tap as the page goes would take the overview with it, and what it asks of changes not applied
        guard case .recipe(key, part, _) = path.last else { return }
        path.removeLast()
        if let next { path.append(.recipe(key, next, line: line)) }
    }
}

// MARK: The words

extension RecipePart {
    var title: LocalizedStringResource {
        switch self {
        case .when: .recipesWhen
        case .then: .recipesThen
        case .more: .recipesMore
        }
    }

    fileprivate func explanation(of item: ScriptItem) -> LocalizedStringResource {
        switch self {
        case .when:
            switch item.kind {
            case .trigger: .recipesWhenTriggerHint
            case .alias: .recipesWhenAliasHint
            case .script: .recipesWhenScriptHint
            case .timer: item.timer.offset ? .recipesWhenOffsetHint : .recipesWhenTimerHint
            case .key: .recipesWhenKeyHint
            case .button: .recipesWhenButtonHint
            }
        case .then: .recipesThenHint
        case .more: .recipesMoreHint
        }
    }
}

extension RecipeWhen {
    fileprivate var words: String {
        let words: LocalizedStringResource =
            switch self {
            case .all: .recipesWhenAll
            case .pattern(let pattern): pattern.words
            case .morePatterns(let count): .recipesWhenMore(count)
            case .nothing: .recipesWhenNone
            case .alias(let pattern): .recipesWhenAlias(pattern)
            case .loading: .recipesWhenScript
            case .events(let events): .recipesWhenEvents(events.joined(separator: ", "))
            case .timer(let time, let offset): offset ? .recipesWhenOffset(time) : .recipesWhenTimer(time)
            case .noTime: .recipesWhenNoTime
            case .key(let key): .recipesWhenKey(key.combination)
            case .noKey: .recipesWhenNoKey
            case .click: .recipesWhenClick
            case .pushDown: .recipesWhenPush
            }
        return String(localized: words)
    }
}

extension TriggerPattern {
    fileprivate var words: LocalizedStringResource {
        switch type {
        case .substring: .recipesWhenSubstring(text)
        case .startOfLine: .recipesWhenStart(text)
        case .exact: .recipesWhenExact(text)
        case .regex: .recipesWhenRegex(text)
        case .lua: .recipesWhenLua(text)
        case .spacer: .recipesWhenSpacer(text)
        case .color: .recipesWhenColor
        case .prompt: .recipesWhenPrompt
        }
    }
}

extension RecipeThen {
    fileprivate var words: String {
        let words: LocalizedStringResource =
            switch self {
            case .send(let command): .recipesThenSend(command)
            case .sendUp(let command): .recipesThenSendUp(command)
            case .lua(let lines): .recipesThenLua(String(localized: .recipesLuaLines(lines)))
            case .highlight: .recipesThenHighlight
            case .sound: .recipesThenSound
            case .nothing: .recipesThenNone
            }
        return String(localized: words)
    }
}

extension RecipeOption {
    fileprivate var words: LocalizedStringResource {
        switch self {
        case .matchAll: .scriptsMatchAll
        case .matchAny: .recipesMatchAny
        case .everyOccurrence: .scriptsEveryOccurrence
        case .onlyPassMatches: .scriptsOnlyPassMatches
        case .keepFiring(let lines): .scriptsKeepFiring(lines)
        }
    }
}
