import MudletCore
import SwiftUI

/// Where the item key can be moved (Android's ItemMoves): into another folder, or a step up or down among the items
/// where it is. With alike it steps over items of its own sort alone, a folder over folders, for One page, which lists
/// the two apart.
@MainActor
struct ScriptMoves {
    let library: ScriptLibrary
    let key: ScriptItemKey
    var alike = false

    // Without a folder deleted with its Undo offered: what moved into it would go with it
    var listed: [ScriptItemInfo] { library.lists[key.kind] ?? [] }
    var item: ScriptItemInfo? { listed.first { $0.id == key.id } }

    /// The folders it can be moved into, the top level as nil
    var targets: [ScriptItemInfo?] { item.map { listed.moveTargets(key.kind, item: $0) } ?? [] }
    /// What keeps it from being moved everywhere
    var stays: ScriptStays? { item.flatMap(listed.stays) }
    /// Whether it is in a module, where the order is kept only while the module is synced
    var inModule: Bool { item.map(listed.inModule) ?? false }
    /// The package whose own folder this is, which an uninstall finds at the top level only
    var packageMoved: String? { item.flatMap { listed.isPackageFolder($0) ? $0.package : nil } }

    func canStep(up: Bool) -> Bool { library.canStep(key, up: up, alike: alike) }
    func step(up: Bool) { library.step(key, up: up, alike: alike) }
}

/// What moves an item, in its row's menu and its page's: each off where it has nowhere for it, with why it stays where
/// something keeps it, in few words, as a menu cuts a text of more than three of its short lines. moveTo opens the list
/// of folders.
struct ScriptMoveButtons: View {
    let moves: ScriptMoves
    let moveTo: () -> Void

    var body: some View {
        if moves.stays != .module {
            Section {
                Button(action: moveTo) {
                    Label {
                        Text(.scriptsMoveTo)
                    } icon: {
                        Image(systemName: "folder")
                    }
                }
                .disabled(moves.targets.isEmpty)
                step(up: true, .scriptsMoveUp, symbol: "arrow.up")
                step(up: false, .scriptsMoveDown, symbol: "arrow.down")
                if let note { Text(note) }
            }
        } else {
            Text(.scriptsMoveMenuModule)
        }
    }

    private var note: LocalizedStringResource? {
        if moves.stays == .insideItem { return .scriptsMoveMenuInsideItem }
        return moves.inModule ? .scriptsMoveMenuInModule : nil
    }

    private func step(up: Bool, _ title: LocalizedStringResource, symbol: String) -> some View {
        Button {
            moves.step(up: up)
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
            }
        }
        .disabled(!moves.canStep(up: up))
    }
}

/// Move on the pages that have it as a row: a menu of what moves the item
struct ScriptMoveMenu: View {
    let moves: ScriptMoves
    /// Whether the rows beside it have symbols
    var symbol = true
    let moveTo: () -> Void

    var body: some View {
        Menu {
            ScriptMoveButtons(moves: moves, moveTo: moveTo)
        } label: {
            Group {
                if symbol {
                    Label {
                        Text(.scriptsMove)
                    } icon: {
                        Image(systemName: "folder")
                    }
                } else {
                    Text(.scriptsMove)
                }
            }
            // A menu takes a tap on its label alone, where a button takes one on the whole of its row
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
    }
}

/// On an item's page, why the folder a module's items came in has no move and no delete; nothing for any other
struct ScriptModuleNote: View {
    let moves: ScriptMoves

    var body: some View {
        if moves.stays == .module {
            Section { Text(.scriptsMoveModule) }
        }
    }
}

/// The folders an item can be moved into, each with those it is in, the top level first, under what becomes of an item
/// of a package or a module moved there
struct ScriptMoveSheet: View {
    let moves: ScriptMoves
    var onMoved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let listed = moves.listed
        NavigationStack {
            List {
                Section {
                    ForEach(moves.targets, id: \.?.id) { target in
                        Button {
                            moves.library.move(moves.key, into: target?.id ?? 0)
                            onMoved()
                            dismiss()
                        } label: {
                            row(target, listed)
                        }
                    }
                } header: {
                    if let note { Text(note).font(.footnote).textCase(nil).sectionFooter() }
                }
            }
            .navigationTitle(Text(.scriptsMoveTitle(moves.item?.shownName ?? "")))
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

    private var note: LocalizedStringResource? {
        if let package = moves.packageMoved { return .scriptsMovePackage(package) }
        return moves.inModule ? .scriptsMoveOutOfModule : nil
    }

    @ViewBuilder
    private func row(_ target: ScriptItemInfo?, _ listed: [ScriptItemInfo]) -> some View {
        if let target {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: listed.path(to: target.id).map(\.shownName).joined(separator: " › "))
                    if listed.inModule(target) {
                        Text(.scriptsMoveInModule).font(.footnote).foregroundStyle(Color.primary)
                    }
                }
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

extension EnvironmentValues {
    /// Opens the folders the item given can be moved into, over the list its row is in; nil outside a library's list
    @Entry var scriptMoveTo: ((ScriptItemKey) -> Void)?
}

extension View {
    /// The list of folders a row's Move to opens, over the whole list, as a row may go while it is open. moved is told
    /// of a move at once, closed once the folders have gone.
    func movesScripts(
        _ library: ScriptLibrary, moved: @escaping (ScriptItemKey) -> Void = { _ in },
        closed: @escaping (ScriptItemKey) -> Void = { _ in }
    ) -> some View {
        modifier(MovesScripts(library: library, moved: moved, closed: closed))
    }

    /// VoiceOver's actions for the moves the item of a row has; none for a row without moves, as a search's result
    func scriptMoveActions(_ moves: ScriptMoves?) -> some View { modifier(ScriptMoveActions(moves: moves)) }
}

private struct MovesScripts: ViewModifier {
    let library: ScriptLibrary
    let moved: (ScriptItemKey) -> Void
    let closed: (ScriptItemKey) -> Void
    @State private var moving: Moving?
    @State private var movedKey: ScriptItemKey?

    private struct Moving: Identifiable {
        let id: ScriptItemKey
    }

    func body(content: Content) -> some View {
        content
            .environment(\.scriptMoveTo, { moving = Moving(id: $0) })
            .sheet(item: $moving) {
                if let movedKey { closed(movedKey) }
                movedKey = nil
            } content: { moving in
                ScriptMoveSheet(moves: ScriptMoves(library: library, key: moving.id)) {
                    movedKey = moving.id
                    moved(moving.id)
                }
            }
    }
}

private struct ScriptMoveActions: ViewModifier {
    let moves: ScriptMoves?
    @Environment(\.scriptMoveTo) private var moveTo

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let moves { ScriptMoveActionButtons(moves: moves, moveTo: moveTo) }
        }
    }
}

/// A view of its own, whose body runs only as something reads the actions: each looks through all the kind's items, which
/// every row would do as the list draws it
private struct ScriptMoveActionButtons: View {
    let moves: ScriptMoves
    let moveTo: ((ScriptItemKey) -> Void)?

    var body: some View {
        if let moveTo, !moves.targets.isEmpty {
            Button(action: { moveTo(moves.key) }) { Text(.scriptsMoveTo) }
        }
        if moves.canStep(up: true) {
            Button(action: { moves.step(up: true) }) { Text(.scriptsMoveUp) }
        }
        if moves.canStep(up: false) {
            Button(action: { moves.step(up: false) }) { Text(.scriptsMoveDown) }
        }
    }
}
