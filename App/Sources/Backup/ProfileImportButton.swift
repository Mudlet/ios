import MudletCore
import SwiftUI
import UniformTypeIdentifiers

/// Import a profile from a `.zip`, as Android's: desktop Mudlet's profile folder zipped, Mudlet Web's export, or this
/// app's own. iOS's file importer hands over the file the player picks, which is checked and unpacked away from the
/// engine's profiles, then named, never over a profile there, and moved in. `imported` gets the name it was added
/// under, for the profile list to read the engine's profiles again.
struct ProfileImportButton: View {
    /// The engine's data folder, which holds `mudlet/profiles`
    let dataFolder: URL
    /// The profiles there now, whose names an import may not take, ignoring case
    let names: [String]
    let imported: (String) -> Void

    @State private var picking = false
    @State private var state: ImportState?
    @State private var naming: UnpackedProfile?
    @State private var lastUnpacked: URL?
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading) {
            Button(.backupImportButton) { picking = true }
                .disabled(state == .reading || state == .importing)
            if let status {
                Text(status)
                    .font(.footnote)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error as CocoaError) where error.code == .userCancelled: break
            case .failure(let error): state = .failed(error.localizedDescription)
            }
        }
        .sheet(item: $naming, onDismiss: discardUnpacked) { unpacked in
            NavigationStack {
                Form {
                    Section {
                        TextField(.backupImportName, text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(install)
                    } footer: {
                        Text(nameProblem ?? .backupImportText)
                    }
                }
                .navigationTitle(Text(.backupImportTitle(unpacked.folder.lastPathComponent)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.backupImportCancel) { naming = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.backupImportConfirm, action: install)
                            .disabled(nameProblem != nil)
                    }
                }
            }
        }
    }

    private var status: LocalizedStringResource? {
        switch state {
        case nil: nil
        case .reading: .backupImportReading
        case .importing: .backupImporting
        case .imported(let name): .backupImported(name)
        case .refused(let refusal): refusal.why
        case .failed(let why): .backupImportFailed(why)
        }
    }

    /// Why the name typed cannot be taken, or nil
    private var nameProblem: LocalizedStringResource? {
        if let taken = ProfileArchive.taken(names, name) { return .backupImportTaken(taken) }
        return ProfileArchive.usableName(name) ? nil : .backupImportNameRules
    }

    // The picked file is outside the app's sandbox, readable only while its security scope is held: it is unpacked
    // into the app's temporary files at once, and named afterwards
    private func read(_ url: URL) {
        state = .reading
        let picked = ContinuousClock.now
        Task {
            let outcome = await Task.detached { () -> Result<ProfileArchive.Unpacked, Error> in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let staging = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                return Result { try ProfileArchive.unpack(url, into: staging) }
            }.value
            switch outcome {
            case .success(.folder(let folder)):
                // A sheet asked for while the importer is still leaving is never shown, so a small file read at once
                // waits out its dismissal
                try? await Task.sleep(until: picked + .milliseconds(700), clock: .continuous)
                state = nil
                name =
                    ProfileArchive.taken(names, folder.lastPathComponent) == nil
                    ? folder.lastPathComponent : ProfileArchive.freeName(names, folder.lastPathComponent)
                lastUnpacked = folder
                naming = UnpackedProfile(folder: folder)
            case .success(.refused(let refusal, _)):
                state = .refused(refusal)
            case .failure(let error):
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func install() {
        guard let unpacked = naming, nameProblem == nil else { return }
        let profiles = ProfileArchive.profilesFolder(in: dataFolder)
        let chosen = name
        state = .importing
        do {
            try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
            try ProfileArchive.install(unpacked.folder, into: profiles, as: chosen)
            state = .imported(chosen)
            imported(chosen)
        } catch {
            state = .failed(error.localizedDescription)
        }
        naming = nil
    }

    /// The staging folder goes once the sheet does, whether the profile was moved out of it or not
    private func discardUnpacked() {
        guard let folder = lastUnpacked else { return }
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
        lastUnpacked = nil
    }
}

/// A profile unpacked from a picked file, waiting for its name
struct UnpackedProfile: Identifiable {
    let folder: URL
    var id: URL { folder }
}

enum ImportState: Equatable {
    case reading, importing
    case imported(String)
    case refused(ProfileArchive.Refusal)
    case failed(String)
}

extension ProfileArchive.Refusal {
    /// Why a picked file was not imported, as the player reads it
    var why: LocalizedStringResource {
        switch self {
        case .notAZip: .backupImportNotAZip
        case .unreadableName: .backupImportUnreadableName
        case .notOneFolder: .backupImportNotOneFolder
        case .severalFolders: .backupImportSeveralFolders
        case .unsafePath: .backupImportUnsafePath
        case .noSave: .backupImportNoSave
        case .tooLarge: .backupImportTooLarge
        }
    }
}
