import MudletCore
import SwiftUI

/// The Workbench design's page of an item (Android's WorkbenchItem): its Lua first, and all else it has on a second
/// tab. What is changed on either is one draft, which Apply saves, and Back asks whether to discard. Apply's check of
/// the Lua brings the Lua's tab to the front, where the field says what it found and goes to its line.
struct WorkbenchItemView: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var path: [ScriptRoute]
    /// Closes the library, which keeps the draft
    let toGame: () -> Void
    @State private var tab = WorkbenchTab.code
    @State private var askDiscard = false
    @State private var moving = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var item: ScriptItem? { library.item(key) }
    private var hasDraft: Bool { library.drafts[key] != nil }

    var body: some View {
        Group {
            if let item {
                page(item)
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
        .barTitle(Text(verbatim: item?.name ?? ""))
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
                    // On each Apply, as the same Lua checked again finds the same problem, which changes nothing
                    if library.luaProblem(key) != nil { tab = .code }
                } label: {
                    Text(.scriptsApply)
                }
                .disabled(!hasDraft)
                .keyboardShortcut("s", modifiers: .command)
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

    @ViewBuilder
    private func page(_ item: ScriptItem) -> some View {
        let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
        if item.isPackageFolder {
            // A package's own folder keeps no Lua: its settings alone
            tabForm(item) { settings(item, binding) }
        } else {
            VStack(spacing: 0) {
                picker(item)
                // A TabView, its own bar hidden, for what it keeps: the tab behind is off the screen, so out of
                // VoiceOver's and the keyboard's reach, yet its views stay, and with them the Lua's undo, cursor and
                // scroll. A Form hidden behind the other still showed VoiceOver its rows
                TabView(selection: $tab) {
                    tabForm(item) {
                        LuaField(code: binding.script, problem: library.luaProblem(key))
                    }
                    .toolbar(.hidden, for: .tabBar)
                    .tag(WorkbenchTab.code)
                    tabForm(item) { settings(item, binding) }
                        .toolbar(.hidden, for: .tabBar)
                        .tag(WorkbenchTab.settings)
                }
            }
        }
    }

    private func tabForm(_ item: ScriptItem, @ViewBuilder content: () -> some View) -> some View {
        Form {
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
            content()
        }
    }

    // A menu where the segments would truncate their words (the accessibility sizes, a long language's words), as the
    // package manager's views: a menu has the room
    private func picker(_ item: ScriptItem) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                tabPicker(item).pickerStyle(.menu)
            } else {
                ViewThatFits(in: .horizontal) {
                    tabPicker(item).pickerStyle(.segmented)
                    tabPicker(item).pickerStyle(.menu)
                }
            }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }

    // Named by the item, which VoiceOver reads before the tab it is on
    private func tabPicker(_ item: ScriptItem) -> some View {
        Picker(selection: $tab) {
            Text(.workbenchCode).tag(WorkbenchTab.code)
            Text(.workbenchSettings).tag(WorkbenchTab.settings)
        } label: {
            Text(verbatim: item.name)
        }
    }

    @ViewBuilder
    private func settings(_ item: ScriptItem, _ binding: Binding<ScriptItem>) -> some View {
        Section {
            // The list's, which follows a switch at once, as the item's own changes only once it is opened again
            let enabled = library.lists[key.kind]?.first { $0.id == key.id }?.enabled ?? item.enabled
            Toggle(isOn: Binding(get: { enabled }, set: { library.enable(key, $0) })) {
                Text(.workbenchOn)
                // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
                Text(.workbenchOnHint).foregroundStyle(Color.primary)
            }
        }
        Section {
            TextField(text: binding.name) {
                Text(.scriptsName)
            }
            .autocorrectionDisabled()
        } header: {
            Text(.scriptsName).sectionHeading()
        }
        ScriptKindFields(item: binding, siblings: library.lists[key.kind] ?? [])
        Section {
            // Back asks to discard a draft, and the library's Done is not on this page
            Button(action: toGame) {
                Label {
                    Text(.scriptsBackToGame)
                } icon: {
                    Image(systemName: "gamecontroller")
                }
            }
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
            if !item.isPackageFolder {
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
            }
        }
    }
}

enum WorkbenchTab: Hashable {
    case code, settings
}
