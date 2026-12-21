import MudletCore
import SwiftUI

/// An item's page (Android's ScriptItemScreen): its name, what its kind has, and its Lua, as a draft the library keeps
/// until Apply saves it. Leaving with a draft asks whether to keep editing or discard it; a trip to the game keeps it.
struct ScriptItemView: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var path: [ScriptRoute]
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
                        library.discard(key)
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
        .confirmationDialog(Text(.scriptsDiscardTitle), isPresented: $askDiscard, titleVisibility: .visible) {
            Button(role: .destructive) {
                library.discard(key)
                dismiss()
            } label: {
                Text(.scriptsDiscard)
            }
            Button(role: .cancel) {
            } label: {
                Text(.scriptsKeepEditing)
            }
        }
        .sheet(isPresented: $moving) {
            if let item {
                ScriptMoveSheet(library: library, item: item, targets: library.moveTargets(key))
            }
        }
        .onAppear {
            if library.saved[key] == nil || library.drafts[key] == nil { library.open(key) }
        }
    }

    private func form(_ item: ScriptItem) -> some View {
        let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
        return Form {
            if !item.error.isEmpty {
                Section {
                    Label {
                        Text(.scriptsItemNotRunning(item.error))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .foregroundStyle(.red)
                }
            }
            Section {
                TextField(text: binding.name) {
                    Text(.scriptsName)
                }
                .autocorrectionDisabled()
            } header: {
                Text(.scriptsName)
            }
            ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [])
            if !item.isPackageFolder {
                LuaField(code: binding.script, problem: library.luaProblem(key))
            }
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(targets, id: \.?.id) { target in
                Button {
                    library.move(item.key, into: target?.id ?? 0)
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
