import MudletCore
import SwiftUI

/// An item's page (Android's ScriptItemScreen): its name, what its kind has, and its Lua, as a draft the library keeps
/// until Apply saves it. Leaving with a draft asks whether to keep editing or discard it; a trip to the game keeps it.
struct ScriptItemView: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var path: [ScriptRoute]
    /// Whether it is the Recipes design's: an overview, each part of the item changed on a page of its own. A folder's
    /// is the current design's all the same, as its parts are no recipe's
    var recipes = false
    /// The Lua's line the page opened to go to, nil where it opened for the item
    var opensAt: Int? = nil
    let toGame: () -> Void
    @State private var line: Int?
    @State private var asked = false
    @State private var askDiscard = false
    @State private var moving = false
    @Environment(\.dismiss) private var dismiss

    private var item: ScriptItem? { library.item(key) }
    private var hasDraft: Bool { library.drafts[key] != nil }
    private var moves: ScriptMoves { ScriptMoves(library: library, key: key) }

    var body: some View {
        Group {
            if let item {
                form(item)
            } else if let reason = library.unopened[key] {
                ContentUnavailableView {
                    Text(.scriptsItemUnopened)
                } description: {
                    Text(verbatim: reason)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text(verbatim: item?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(hasDraft)
        .toolbar {
            if hasDraft {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        askDiscard = true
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
                .disabled(!hasDraft)
                .keyboardShortcut("s", modifiers: .command)
            }
            ToolbarItem(placement: .secondaryAction) { BackToGameButton(toGame: toGame) }
            if let item {
                ToolbarItemGroup(placement: .secondaryAction) {
                    ScriptMoveButtons(moves: moves) { moving = true }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button(role: .destructive) {
                        library.deleteLater(key, name: item.name)
                        if !path.leave({ library.isIn($0, key) }) { dismiss() }
                    } label: {
                        Label {
                            Text(.scriptsDelete)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                    .disabled(moves.stays == .module)
                }
            }
        }
        .discardQuestion($askDiscard, toGame: toGame) {
            library.discard(key)
            dismiss()
        }
        .sheet(isPresented: $moving) {
            ScriptMoveSheet(moves: moves)
        }
        // Read again though there is a draft, which is kept: the game's scripts may have changed the item since, or
        // switched it, which the list says
        .onAppear {
            library.open(key)
            library.ask(key.kind)
            if !asked { line = opensAt }
            asked = true
        }
    }

    private func form(_ item: ScriptItem) -> some View {
        let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
        return ScrollViewReader { page in
            fields(item, binding)
                // The list makes the Lua's row, which then goes to the line, only near the screen
                .onChange(of: line, initial: true) { _, line in
                    guard line != nil else { return }
                    // Once the list has the rows of the item read again as the page opened, which may be fewer
                    Task { @MainActor in page.scrollTo(LuaField.row, anchor: .top) }
                }
        }
    }

    private func fields(_ item: ScriptItem, _ binding: Binding<ScriptItem>) -> some View {
        Form {
            // The saved item's: a draft keeps the error there was when it began
            if let error = library.problemButLua(key) {
                Section { ScriptItemNotice(error: error) }
            }
            // Which has no field for its Lua to say it over
            if library.isButtonPackage(key), let problem = library.luaProblem(key) {
                Section { ScriptItemNotice(problem: problem) }
            }
            if recipes && !item.folder {
                if let problem = library.luaProblem(key) {
                    Section {
                        ScriptItemNotice(problem: problem) { line in
                            // A second tap as the page comes would open it twice
                            guard path.last?.isPage(of: key) == true else { return }
                            path.append(.recipe(key, .then, line: line))
                        }
                    }
                }
                RecipeOverview(library: library, item: item)
            } else {
                Section { ScriptItemSwitch(library: library, item: item) }
                ScriptNameField(name: binding.name)
                ScriptModuleNote(moves: moves)
                ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [])
                if !library.isButtonPackage(key) {
                    LuaField(code: binding.script, problem: library.luaProblem(key), line: $line)
                }
            }
        }
    }

}

/// An item's switch, first on its page, as a new timer, toolbar or button starts off, as on the desktop, and Apply
/// leaves it so
struct ScriptItemSwitch: View {
    let library: ScriptLibrary
    let item: ScriptItem

    var body: some View {
        // The list's, which follows a switch at once, as the item's own changes only once it is opened again
        let listed = library.lists[item.kind]?.first { $0.id == item.id }
        let enabled = listed?.enabled ?? item.enabled
        // A button switched on in a toolbar that is still off, as each starts
        let idle = listed.map { $0.enabled && !$0.active && $0.error.isEmpty } ?? false
        Toggle(isOn: Binding(get: { enabled }, set: { library.enableAsShown(item.key, $0) })) {
            Text(.workbenchOn)
            // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
            Text(idle ? .scriptsRowIdle : hint(enabled)).foregroundStyle(Color.primary)
        }
    }

    private func hint(_ enabled: Bool) -> LocalizedStringResource {
        // Mudlet runs a script's Lua as it is saved, on or off
        if item.kind == .script { return enabled ? .scriptsOnHintScript : .scriptsOffHintScript }
        return enabled ? .workbenchOnHint : .scriptsOffHint
    }
}

extension ScriptLibrary {
    /// The folder a package or module's buttons came in, which Mudlet keeps as the package made it: it has no Lua. One
    /// of another kind has some, as on the desktop
    func isButtonPackage(_ key: ScriptItemKey) -> Bool {
        guard key.kind == .button, let buttons = lists[.button], let item = buttons.first(where: { $0.id == key.id })
        else { return false }
        return buttons.isPackageFolder(item)
    }
}

/// The way to the game from an item's page, whose Back asks to discard a draft and which has not the library's Done: what
/// was changed is there to go on with
struct BackToGameButton: View {
    let toGame: () -> Void

    var body: some View {
        Button(action: toGame) {
            Label {
                Text(.scriptsBackToGame)
            } icon: {
                Image(systemName: "gamecontroller")
            }
        }
    }
}

extension View {
    /// Asks before an item's page is left whose changes are not applied, and says that a look at the game keeps them
    func discardQuestion(
        _ asked: Binding<Bool>, toGame: @escaping () -> Void, discard: @escaping () -> Void
    ) -> some View {
        confirmationDialog(Text(.scriptsDiscardTitle), isPresented: asked, titleVisibility: .visible) {
            BackToGameButton(toGame: toGame)
            Button(role: .destructive, action: discard) {
                Text(.scriptsDiscard)
            }
            Button(role: .cancel) {
            } label: {
                Text(.scriptsKeepEditing)
            }
        } message: {
            Text(.scriptsDiscardText)
        }
    }
}
