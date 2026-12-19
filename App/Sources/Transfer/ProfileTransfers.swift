import Foundation
import MudletCore
import Observation

/// The copies, exports and import under way or just ended, held by the app rather than a screen: the editor's sheet
/// can close and the list can scroll while a large profile is still being written, as on Android, where they outlive
/// the composition (`ui/profiles/ProfileCopy.kt`, `ProfileExport.kt`, `ProfileImport.kt`). The file work runs off the
/// main actor; its outcome comes back to it.
@MainActor
@Observable
final class ProfileTransfers {
    let engine: AppEngine
    let files: ProfileFiles

    private(set) var copies: [String: CopyState] = [:]
    private(set) var exports: [String: ExportState] = [:]
    private(set) var importState: ImportState?
    @ObservationIgnored private var checking: UUID?

    /// files: by default a scratch folder of this window's own, as each of an iPad's windows has its transfers
    init(engine: AppEngine, files: ProfileFiles = AppFiles.profileFiles(scratch: UUID().uuidString)) {
        self.engine = engine
        self.files = files
    }

    /// The names a new profile may not take: the engine's profiles, and the folders it has not listed yet
    func takenNames() -> [String] {
        files.folderNames() + engine.profiles.map(\.name)
    }

    // MARK: Copy

    /// Only one copy at a time, as each begins by clearing what a copy cut short left behind
    var copyBusy: Bool { copies.values.contains(.running) }

    func forgetEndedCopy(_ source: String) {
        if copies[source] != .running { copies[source] = nil }
    }

    /// Copies the profile source as name; with withPassword, the password stored for it too
    func copy(_ source: String, as name: String, kind: ProfileFiles.CopyKind, withPassword: Bool) {
        guard !copyBusy, engine.game(source) == nil else { return }
        // Before the copy's folder is in place, as from then on the engine lists it, which connects with them
        guard forgetLeftPasswords(name) else {
            copies[source] = .failed(String(localized: .profileNewPasswordNotCleared(name)))
            return
        }
        copies[source] = .running
        let files = files
        Task {
            let outcome = await Task.detached { () -> Result<ProfileFiles.Copied, any Error> in
                Result { try files.copy(source, as: name, kind: kind) }
            }.value
            switch outcome {
            case .success(let copied):
                let trouble = copyPasswords(source, to: name, withPassword: withPassword)
                engine.refresh()
                copies[source] = .done(
                    name: copied.name, settingsUnreadable: copied.unreadableSettings != nil, passwordTrouble: trouble)
            case .failure(let error):
                copies[source] = .failed(Self.why(error))
            }
        }
    }

    /// Gives the copy its source's stored password if asked for, else none, and never a proxy's password, as
    /// desktop; a profile of the copy's name may have left either behind
    private func copyPasswords(_ source: String, to name: String, withPassword: Bool) -> PasswordTrouble? {
        // What an earlier profile of the name left is gone already (copy); a proxy's password never goes to a copy
        guard withPassword else { return nil }
        let stored = (try? engine.passwords.password(source)) ?? nil
        return stored.map { engine.passwords.set(name, $0) } == true ? nil : .notCopied
    }

    /// Forgets what an earlier profile of the name left in the Keychain, as a new profile under it would log in with
    /// it; false if either password could not be removed. A name a profile or its folder has keeps its passwords:
    /// they are that profile's own.
    func forgetLeftPasswords(_ name: String) -> Bool {
        if ProfileArchive.taken(takenNames(), name) != nil { return true }
        let game = engine.passwords.forget(name)
        let proxy = engine.passwords.forget(name, .proxy)
        return game && proxy
    }

    // MARK: Export

    /// Only one export at a time, as each begins by removing the file the last one wrote
    var exportBusy: Bool { exports.values.contains(.running) }

    func forgetEndedExport(_ name: String) {
        if exports[name] != .running { exports[name] = nil }
    }

    /// Writes the profile as a .zip for the player to share or save
    func export(_ name: String) {
        guard engine.game(name) == nil, !exportBusy else { return }
        exports = [name: .running]
        let files = files
        Task {
            let outcome = await Task.detached { () -> Result<URL, any Error> in
                Result { try files.export(name, on: Date()) }
            }.value
            switch outcome {
            case .success(let archive): exports[name] = .done(archive)
            case .failure(let error): exports[name] = .failed(Self.why(error))
            }
        }
    }

    // MARK: Import

    /// Unpacks a file the player picked, for them to name
    func importPicked(_ url: URL) {
        if let state = importState, !state.ended { return }
        importState = .unpacking
        unpack(url) { [weak self] ready in self?.importState = ready }
    }

    /// Checks a file another app opened with Mudlet, writing nothing, to offer it to the player; false while another
    /// import is being read or written. A picked file waiting for its name is dropped.
    @discardableResult
    func importOpened(_ opened: URL) -> Bool {
        switch importState {
        case nil, .offered: break
        case .ready(let folder, _): cancel(folder)
        case let state?: if !state.ended { return false }
        }
        // Nothing is reading an earlier opened file now, so the inbox copy may go
        let url = AppFiles.adopt(opened, into: files.scratch)
        importState = .checking
        let check = UUID()
        checking = check
        let folders = files.folderNames()
        Task {
            let checked = await Task.detached { () -> ImportState in
                Self.reading(url) {
                    switch try ProfileArchive.check($0) {
                    case .profile(let contents): .offered(url, contents, folders)
                    case .refused(let refusal, _): .refused(refusal)
                    }
                }
            }.value
            // A check the player dismissed, or one a newer file replaced, has nothing left to say
            if importState == .checking && checking == check { importState = checked }
        }
        return true
    }

    /// Imports the file offered as name, unpacking it with the same checks again, as it may have changed
    func importOffered(_ url: URL, as name: String) {
        importState = .unpacking
        unpack(url) { [weak self] unpacked in
            guard let self else { return }
            if case .ready(let folder, _) = unpacked {
                install(folder, as: name)
            } else {
                importState = unpacked
            }
        }
    }

    func install(_ folder: URL, as name: String) {
        importState = .installing
        // Before the folder is in place, as from then on the engine lists the profile, which connects with them
        guard forgetLeftPasswords(name) else {
            cancel(folder)
            importState = .failed(String(localized: .profileImportPasswordNotCleared(name)))
            return
        }
        let files = files
        Task {
            let outcome = await Task.detached { () -> Result<Void, any Error> in
                Result { try files.install(folder, as: name) }
            }.value
            switch outcome {
            case .success:
                engine.refresh()
                importState = .done(name)
            case .failure(let error):
                importState = .failed(Self.why(error))
            }
        }
    }

    /// Drops an unpacked file the player did not name
    func cancel(_ folder: URL) {
        importState = nil
        let files = files
        Task.detached { files.discard(folder) }
    }

    /// Drops a file opened from another app while it is checked or offered, before anything of it is written
    func dismissOpened() {
        switch importState {
        case .checking, .offered:
            checking = nil
            importState = nil
        default: break
        }
    }

    func forgetEndedImport() {
        if importState?.ended == true { importState = nil }
    }

    private func unpack(_ url: URL, then: @escaping @MainActor (ImportState) -> Void) {
        let files = files
        Task {
            let unpacked = await Task.detached { () -> ImportState in
                let folders = files.folderNames()
                return Self.reading(url) {
                    switch try files.unpack($0) {
                    case .folder(let folder): .ready(folder, folders)
                    case .refused(let refusal, _): .refused(refusal)
                    }
                }
            }.value
            then(unpacked)
        }
    }

    // A file from the document picker or another app is the app's to read only while it says so
    private nonisolated static func reading(_ url: URL, _ body: (URL) throws -> ImportState) -> ImportState {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            return try body(url)
        } catch {
            return .failed(why(error))
        }
    }

    nonisolated static func why(_ error: any Error) -> String {
        if let problem = error as? ProfileFiles.NameProblem {
            switch problem {
            case .unusable: return String(localized: .profileNameRules)
            case .taken(let name): return String(localized: .profileNameTaken(name))
            }
        }
        return error.localizedDescription
    }
}

/// How the password stored for a copy is not what the player chose in its dialog
enum PasswordTrouble: Hashable {
    /// The password asked for is not stored for the copy
    case notCopied
}

enum CopyState: Hashable {
    case running
    /// Copied as the profile name. settingsUnreadable: of a copy of the settings, the profile's save could not be
    /// read, so the copy has its connection details alone.
    case done(name: String, settingsUnreadable: Bool, passwordTrouble: PasswordTrouble?)
    case failed(String)
}

enum ExportState: Hashable {
    case running
    /// Written to archive, for the player to share or save
    case done(URL)
    case failed(String)
}

enum ImportState: Hashable {
    /// Reading through a file another app opened with Mudlet, making the import's checks, writing nothing
    case checking
    /// A file another app opened that passed the checks, for the player to name; nothing of it is written yet.
    /// The folders are the profile folders there were then.
    case offered(URL, ProfileArchive.Contents, [String])
    case unpacking
    /// Unpacked into the folder, under the name the archive gave it, for the player to name
    case ready(URL, [String])
    case installing
    case done(String)
    case refused(ProfileArchive.Refusal)
    case failed(String)

    /// Whether the player can start another import
    var ended: Bool {
        switch self {
        case .done, .refused, .failed: true
        default: false
        }
    }
}
