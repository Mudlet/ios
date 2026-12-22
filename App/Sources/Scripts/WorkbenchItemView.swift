import MudletCore
import SwiftUI
import UIKit

/// The Workbench design's page of an item (Android's WorkbenchItem): its Lua first, and all else it has on a second
/// tab. What is changed on either is one draft, which Apply saves, and Back asks whether to discard. Why the item does
/// not run stays over both, in view however far a tab is scrolled, with a button that goes to the Lua's line.
struct WorkbenchItemView: View {
    let library: ScriptLibrary
    let key: ScriptItemKey
    @Binding var path: [ScriptRoute]
    /// Closes the library, which keeps the draft
    let toGame: () -> Void
    @State private var tab = WorkbenchTab.code
    @State private var line: Int?
    @State private var noticeHeight: CGFloat = 0
    /// The page's, less the keyboard while it is up
    @State private var pageHeight: CGFloat = 0
    @State private var askDiscard = false
    @State private var moving = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var item: ScriptItem? { library.item(key) }
    private var hasDraft: Bool { library.drafts[key] != nil }
    /// Why the item does not run, but for its Lua. The saved item's: a draft keeps the error there was when it began
    private var error: String { library.saved[key]?.error ?? "" }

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
                    if library.apply(key) { showProblem() }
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
        // Read again though there is a draft, which is kept: the game's scripts may have changed the item since
        .onAppear { library.open(key) }
    }

    /// Puts the keyboard away where it leaves no room to say why what was just applied does not run; elsewhere the
    /// player types on. A moment later, as the library's "Saved" bar takes its height from the page first
    private func showProblem() {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard library.luaProblem(key) != nil || !error.isEmpty, !hasDraft, noticeRoom == 0 else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    private func page(_ item: ScriptItem) -> some View {
        let binding = Binding<ScriptItem>(get: { library.item(key) ?? item }, set: { library.edit($0) })
        return VStack(spacing: 0) {
            notice
            if item.isPackageFolder {
                // A package's own folder keeps no Lua: its settings alone
                Form { settings(item, binding) }
            } else {
                picker(item)
                // A TabView, its own bar hidden, for what it keeps: the tab behind is off the screen, so out of
                // VoiceOver's and the keyboard's reach, yet its views stay, and with them the Lua's undo, cursor and
                // scroll. A Form hidden behind the other still showed VoiceOver its rows
                TabView(selection: $tab) {
                    Form { LuaField(code: binding.script, line: $line) }
                        .toolbar(.hidden, for: .tabBar)
                        .tag(WorkbenchTab.code)
                    Form { settings(item, binding) }
                        .toolbar(.hidden, for: .tabBar)
                        .tag(WorkbenchTab.settings)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            pageHeight = $0
        }
    }

    // What the notice may take: what the tabs do without past 250 points, or a line of it. None on a phone on its side
    // with the keyboard up, whose few lines are the Lua's
    private var noticeRoom: CGFloat { pageHeight < 180 ? 0 : max(44, min(pageHeight - 250, 200)) }

    @ViewBuilder private var notice: some View {
        let problem = library.luaProblem(key)
        if noticeRoom > 0, problem != nil || !error.isEmpty {
            // As tall as what it says, scrolled past its room, as at the largest text sizes
            ScrollView {
                Group {
                    if let problem {
                        ScriptItemNotice(problem: problem) {
                            tab = .code
                            line = $0
                        }
                    } else {
                        ScriptItemNotice(error: error)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.top, 8)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    noticeHeight = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(noticeHeight, noticeRoom))
            .background(Color(.systemGroupedBackground))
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
