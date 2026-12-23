import MudletCore
import SwiftUI
import UniformTypeIdentifiers

/// The profile list's Import: a `.zip` of one profile's folder, as Export writes it or as a player zips desktop's,
/// picked in Files (Android's `ProfileImport.kt`). It is unpacked and checked away from the engine's profiles, then
/// added under a name the player confirms, which is never one a profile already has. The picker is the list's
/// (`profileImporter`), as a toolbar item can be rebuilt or folded into a menu while it shows.
struct ProfileImportButton: View {
    @Binding var picking: Bool
    var hasKey = true

    @Environment(ProfileTransfers.self) private var transfers

    var body: some View {
        Button {
            picking = true
        } label: {
            Label {
                Text(.profilesImport)
            } icon: {
                Image(systemName: "square.and.arrow.down")
            }
        }
        .disabled(transfers.importBusy)
        .keyboardShortcut(hasKey ? KeyboardShortcut("i", modifiers: .command) : nil)
    }
}

extension View {
    /// Files' picker for the list's Import
    func profileImporter(isPresented: Binding<Bool>) -> some View {
        modifier(ProfileImporter(isPresented: isPresented))
    }

    /// The import's sheet, over the transfers' window's screen in front (`transferHost`): how reading the file goes,
    /// the name to import it under, and how it ended. A file another app opened with Mudlet shows here too, as the
    /// list's Import may be out of sight; nothing of it is written until the player confirms. shown: whether this
    /// screen is the one it shows over.
    func profileImportSheet(_ transfers: ProfileTransfers, shown: Bool) -> some View {
        sheet(
            isPresented: Binding(
                get: { shown && transfers.importState != nil },
                set: { if !$0 { ImportSheet.dismissed(transfers) } })
        ) {
            ImportSheet()
                .transferHost()
                .environment(transfers)
        }
    }
}

private struct ProfileImporter: ViewModifier {
    @Binding var isPresented: Bool

    @Environment(ProfileTransfers.self) private var transfers

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $isPresented, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url): transfers.importPicked(url)
            case .failure(let error): transfers.importPickFailed(error)
            }
        }
    }
}

private struct ImportSheet: View {
    @Environment(ProfileTransfers.self) private var transfers

    /// What a swipe down does: drops a file not yet written, and forgets an import that has ended. While it unpacks
    /// or installs, which cannot be stopped part way, the sheet stays.
    @MainActor static func dismissed(_ transfers: ProfileTransfers) {
        switch transfers.importState {
        case .checking, .offered: transfers.dismissOpened()
        case .ready(let folder, _): transfers.cancel(folder)
        case let state? where state.ended: transfers.forgetEndedImport()
        default: break
        }
    }

    var body: some View {
        switch transfers.importState {
        case .offered(let url, let contents, let folders):
            let taken = folders + transfers.engine.profiles.map(\.name)
            ProfileNameSheet(
                title: Text(.profileImportTitle(contents.name)),
                explanation: Text(.profileImportText),
                details: Text(.profileFileContents(contents.bytes.formatted(.byteCount(style: .file)))),
                confirm: Text(.profileImport),
                initialName: ProfileFiles.importName(contents.name, taken: taken),
                taken: taken,
                onConfirm: { transfers.importOffered(url, as: $0) },
                onCancel: { transfers.dismissOpened() })
        case .ready(let folder, let folders):
            let taken = folders + transfers.engine.profiles.map(\.name)
            ProfileNameSheet(
                title: Text(.profileImportTitle(folder.lastPathComponent)),
                explanation: Text(.profileImportText),
                confirm: Text(.profileImport),
                initialName: ProfileFiles.importName(folder.lastPathComponent, taken: taken),
                taken: taken,
                onConfirm: { transfers.install(folder, as: $0) },
                onCancel: { transfers.cancel(folder) })
        case let state?:
            ImportStatusView(state: state)
                .interactiveDismissDisabled(!state.ended && state != .checking)
        case nil:
            EmptyView()
        }
    }
}

private struct ImportStatusView: View {
    let state: ImportState

    @Environment(ProfileTransfers.self) private var transfers

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !state.ended {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                    Text(status)
                        .foregroundStyle(failed ? Color.red : Color.primary)
                }
            }
            .navigationTitle(Text(.profileFileTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if state.ended {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            transfers.forgetEndedImport()
                        } label: {
                            Text(.ok)
                        }
                    }
                } else if state == .checking {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            transfers.dismissOpened()
                        } label: {
                            Text(.cancel)
                        }
                    }
                }
            }
        }
        .announcing(status)
    }

    private var failed: Bool {
        switch state {
        case .refused, .failed: true
        default: false
        }
    }

    private var status: LocalizedStringResource {
        switch state {
        case .checking, .unpacking, .offered, .ready: .profileImportUnpacking
        case .installing: .profileImporting
        case .done(let name): .profileImported(name)
        case .failed(let why): .profileImportFailed(why)
        case .refused(let refusal):
            switch refusal {
            case .notAZip: .profileImportNotAZip
            case .unreadableName: .profileImportUnreadableName
            case .notOneFolder: .profileImportNotOneFolder
            case .severalFolders: .profileImportSeveralFolders
            case .unsafePath: .profileImportUnsafePath
            case .noSave: .profileImportNoSave
            case .tooLarge: .profileImportTooLarge
            }
        }
    }
}
