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
    let toGame: () -> Void
    @State private var askDiscard = false
    @State private var moving = false
    @Environment(\.dismiss) private var dismiss

    private var item: ScriptItem? { library.item(key) }
    private var hasDraft: Bool { library.drafts[key] != nil }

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
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        moving = true
                    } label: {
                        Label {
                            Text(.scriptsMove)
                        } icon: {
                            Image(systemName: "folder")
                        }
                    }
                    .disabled(library.moveTargets(key).isEmpty)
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
                    .disabled(item.isPackageFolder)
                }
            }
        }
        .discardQuestion($askDiscard, toGame: toGame) {
            library.discard(key)
            dismiss()
        }
        .sheet(isPresented: $moving) {
            if let item {
                ScriptMoveSheet(library: library, item: item, targets: library.moveTargets(key))
            }
        }
        // Read again though there is a draft, which is kept: the game's scripts may have changed the item since
        .onAppear { library.open(key) }
    }

    private func form(_ item: ScriptItem) -> some View {
        let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
        return Form {
            // The saved item's: a draft keeps the error there was when it began
            if let error = library.saved[key]?.error, !error.isEmpty {
                Section { ScriptItemNotice(error: error) }
            }
            if recipes && !item.folder {
                if let problem = library.luaProblem(key) {
                    Section {
                        ScriptItemNotice(problem: problem) { line in
                            // A second tap as the page comes would open it twice
                            if path.last == .item(key) { path.append(.recipe(key, .then, line: line)) }
                        }
                    }
                }
                RecipeOverview(library: library, item: item)
            } else {
                ScriptNameField(name: binding.name)
                ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [])
                if !item.isPackageFolder {
                    LuaField(code: binding.script, problem: library.luaProblem(key))
                }
            }
        }
    }

}

/// An item's switch, on the pages of the designs that have it there
struct ScriptItemSwitch: View {
    let library: ScriptLibrary
    let item: ScriptItem

    var body: some View {
        // The list's, which follows a switch at once, as the item's own changes only once it is opened again
        let enabled = library.lists[item.kind]?.first { $0.id == item.id }?.enabled ?? item.enabled
        Toggle(isOn: Binding(get: { enabled }, set: { library.enable(item.key, $0) })) {
            Text(.workbenchOn)
            // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
            Text(.workbenchOnHint).foregroundStyle(Color.primary)
        }
    }
}

extension ScriptItem {
    /// A package's own folder, which keeps no Lua and cannot be deleted here
    var isPackageFolder: Bool { folder && parent == 0 && !package.isEmpty }
}

extension ScriptLibrary {
    /// The folders key can be moved into, the top level as nil
    func moveTargets(_ key: ScriptItemKey) -> [ScriptItemInfo?] {
        let items = lists[key.kind] ?? []
        guard let info = items.first(where: { $0.id == key.id }) else { return [] }
        return items.moveTargets(key.kind, item: info)
    }
}

/// The folders an item can be moved into, each with those it is in, the top level first
struct ScriptMoveSheet: View {
    let library: ScriptLibrary
    let item: ScriptItem
    let targets: [ScriptItemInfo?]
    var onMoved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(targets, id: \.?.id) { target in
                Button {
                    library.move(item.key, into: target?.id ?? 0)
                    onMoved()
                    dismiss()
                } label: {
                    if let target {
                        let path = (library.lists[item.kind] ?? []).path(to: target.id).map(\.name)
                        Label {
                            Text(verbatim: path.joined(separator: " › "))
                        } icon: {
                            Image(systemName: "folder")
                        }
                    } else {
                        Label {
                            Text(.scriptsMoveTop)
                        } icon: {
                            Image(systemName: "list.bullet")
                        }
                    }
                }
            }
            .navigationTitle(Text(.scriptsMoveTitle(item.name)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.scriptsCancel)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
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
