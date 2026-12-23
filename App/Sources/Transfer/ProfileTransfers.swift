import Foundation
import MudletCore
import Observation
import os

/// The copies, exports and import under way or just ended, held by the app rather than a screen: the editor's sheet
/// can close and the list can scroll while a large profile is still being written, as on Android, where they outlive
/// the composition (`ui/profiles/ProfileCopy.kt`, `ProfileExport.kt`, `ProfileImport.kt`). The file work runs off the
/// main actor; its outcome comes back to it.
@MainActor
@Observable
final class ProfileTransfers {
    let engine: AppEngine
    private let window: UUID?
    let files: ProfileFiles

    private(set) var copies: [String: CopyState] = [:]
    private(set) var exports: [String: ExportState] = [:]
    private(set) var importState: ImportState?
    @ObservationIgnored private var checking: UUID?
    /// A copy of another app's file the import reads (`AppFiles.isCopy`): one still in Documents/Inbox, as it could
    /// not be moved out, or a drop's; removed once the import is done with it, as the inbox goes into the player's
    /// backups and a drop's would take room until the next launch
    @ObservationIgnored private var leftCopy: URL?

    /// The screens of the transfers' own window that can present, the one in front last: a screen a sheet covers
    /// presents nothing while it does, so what it raised then would be lost (`transferHost`)
    private(set) var hosts: [UUID] = []
    /// The screen each sheet is presented from, which keeps it while other sheets cover that screen
    private(set) var importHost: UUID?
    private(set) var linkDraftHost: UUID?

    /// What the player is told or asked of a file or a link another app opened, until they answer
    var alert: TransferAlert?
    /// A new game's editor, filled in from a link to an address no profile has
    private(set) var linkDraft: LinkDraft?
    /// Counts the games a link showed, for the screens the game would be hidden behind to close
    private(set) var linkShown = 0
    /// Shows a game a link connected, in whichever layout the app has
    @ObservationIgnored var show: (String) -> Void = { _ in }

    /// What is not presented for a moment, while an alert goes or as what SwiftUI dropped is made afresh: SwiftUI
    /// drops a presentation made while another is dismissed, and makes one again only once its binding was false
    private(set) var holding: Set<Held> = []
    /// Each held presentation's latest hold, so an earlier one's end does not end it
    private var holds: [Held: Int] = [:]
    private var holdCount = 0

    /// Whether the transfers' window has anything to show (`OverlayWindow`)
    var presenting: Bool { importState != nil || alert != nil || linkDraft != nil }

    private nonisolated static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Transfers")

    /// window: the one a link's game is shown in. files: by default a scratch folder of this window's own, as each of
    /// an iPad's windows has its transfers
    init(
        engine: AppEngine, window: UUID? = nil, files: ProfileFiles = AppFiles.profileFiles(scratch: UUID().uuidString)
    ) {
        self.engine = engine
        self.window = window
        self.files = files
    }

    /// The names a new profile may not take: the engine's profiles, and the folders it has not listed yet. Throws if
    /// the profiles folder cannot be read.
    func takenNames() throws -> [String] {
        try files.folderNames() + engine.profiles.map(\.name)
    }

    /// The profile or folder that has name, ignoring case; nil for none. Throws if the profiles folder cannot be read.
    func taken(_ name: String) throws -> String? {
        ProfileArchive.taken(try takenNames(), name)
    }

    // MARK: The screens in front

    func hostAppeared(_ host: UUID) {
        hosts.removeAll { $0 == host }
        hosts.append(host)
    }

    func hostGone(_ host: UUID) {
        hosts.removeAll { $0 == host }
        // Its sheets went with it: the screen under it shows them again
        if importHost == host { importHost = hosts.last }
        if linkDraftHost == host { linkDraftHost = hosts.last }
    }

    func linkDraftClosed() {
        linkDraft = nil
    }

    /// Drops what the transfers' window holds but could not show, which would keep it up over the app with nothing on
    /// it; an import being unpacked or written goes on, and shows once it ends
    func dropUnshown() {
        alert = nil
        linkDraft = nil
        switch importState {
        case .checking, .offered: dismissOpened()
        case .ready(let folder, _): cancel(folder)
        case let state? where state.ended: forgetEndedImport()
        default: hold(Set(Held.allCases))
        }
    }

    /// Presents none of `held` for a moment, then what of it is held again
    func hold(_ held: Set<Held>, for duration: Duration = .milliseconds(500)) {
        holdCount += 1
        let count = holdCount
        for each in held { holds[each] = count }
        holding.formUnion(held)
        Task {
            try? await Task.sleep(for: duration)
            for each in held where holds[each] == count {
                holds[each] = nil
                holding.remove(each)
            }
        }
    }

    /// A sheet's screen cannot present it over an alert: the newer replaces the alert, once that has gone
    private func replaceAlert(with sheet: Held) {
        guard alert != nil else { return }
        alert = nil
        hold([sheet])
    }

    // MARK: Links

    /// What another app opened with Mudlet: a `.zip` of a profile is offered for import; a `telnet://` or
    /// `telnets://` link does what desktop's handleTelnetUri does (Android's `GameLinkPrompt.kt`): the player's
    /// profile at its address, or the game of Mudlet's there they have no profile for yet, connects once they have
    /// said yes to a question that names the address, as desktop's connectFromGameLink asks; any other address opens a
    /// new game's editor filled in from the link, which connects nothing. A link never changes a saved profile.
    func opened(_ url: URL, games: [ListedGame]) {
        if url.isFileURL {
            if !importOpened(url) { alert = .fileWhileImporting }
            return
        }
        guard let link = TelnetLink.parse(url) else {
            alert = .notAnAddress
            return
        }
        let profiles = engine.profiles
        let addresses = profiles.map { ProfileAddress(name: $0.name, host: $0.host, port: $0.port) }
        let offered = ListedGames.offered(games, profiles: addresses)
        switch link.target(profiles: profiles, offered: offered, gameNames: games.map(\.name)) {
        case .profile(let profile):
            alert = .question(LinkQuestion(link: link, target: .profile(profile.name)))
        case .game(let game):
            alert = .question(LinkQuestion(link: link, target: .game(game)))
        case .newProfile(let profile):
            let draft =
                profile
                ?? Profile(name: "", host: link.host, port: link.port, tls: link.tls, login: link.login)
            // The newer link's editor replaces one up, as an alert does, once that has gone
            if linkDraft == nil {
                linkDraftHost = hosts.last
                replaceAlert(with: .linkDraft)
            } else {
                alert = nil
                hold([.linkDraft])
            }
            linkDraft = LinkDraft(profile: draft)
        }
    }

    /// The question's yes, as the start screen's tap: an open game comes to the front, connected again if its
    /// connection has ended, else it opens beside the others and connects. The game shown, or to be shown once open,
    /// if one is.
    @discardableResult
    func connectLink(_ question: LinkQuestion) -> String? {
        do {
            let name: String
            switch question.target {
            case .profile(let profile):
                name = profile
            case .game(let game):
                if let profile = question.link.profileIn(engine.profiles) {
                    // One the player added meanwhile at the link's address, as from another window
                    name = profile.name
                } else if ProfileArchive.taken(engine.profiles.map(\.name), game.name) != nil {
                    // One of the game's name added meanwhile at another address: the question named this one
                    alert = .refused(String(localized: .gameLinkChanged(question.link.address)))
                    return nil
                } else if let taken = try taken(game.name) {
                    // A folder the engine has not listed yet, as an import's, which a save would write over
                    alert = .refused(String(localized: .profileNameTaken(taken)))
                    return nil
                } else {
                    // A game that cannot open stays among Mudlet's
                    try engine.checkRoom(for: game.name)
                    // Before the profile is saved: once it is, the same link connects it as the player's own, and
                    // would send a password an earlier profile of the game's name left behind
                    guard try forgetLeftPasswords(game.name) else {
                        alert = .refused(String(localized: .profileLinkPasswordNotCleared(game.name)))
                        return nil
                    }
                    try engine.save(
                        Profile(name: game.name, host: game.host, port: game.port, tls: game.tls), password: nil)
                    name = game.name
                }
            }
            // One a connect still loads is not yet, nor one closing: the connect shows it in this window once loaded
            let wasOpen = engine.isOpen(name)
            if wasOpen {
                engine.setFront(name)
            } else {
                try engine.connect(name, from: window)
            }
            linkShown += 1
            // One it opens is shown in this window once open (`AppEngine.shown`), which the live engine says after the
            // connect returns, and not as a switch, as the list's tap
            if wasOpen {
                show(name)
                // Shown first: a refusal is said over the game
                try engine.connectAgain(name, from: window)
            }
            return name
        } catch {
            alert = .refused(Self.why(error))
            return nil
        }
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
        do {
            guard try forgetLeftPasswords(name) else {
                copies[source] = .failed(String(localized: .profileNewPasswordNotCleared(name)))
                return
            }
        } catch {
            copies[source] = .failed(Self.why(error))
            return
        }
        copies[source] = .running
        let files = files
        // As the copy begins: the source may be opened, and given them, before it ends
        let awaitsDefaults = engine.settings.awaitsDefaults(source)
        Task {
            let outcome = await Task.detached { () -> Result<ProfileFiles.Copied, any Error> in
                Result { try files.copy(source, as: name, kind: kind) }
            }.value
            switch outcome {
            case .success(let copied):
                if let unreadable = copied.unreadableSettings {
                    Self.log.notice("Copied settings without the save: \(unreadable, privacy: .private)")
                }
                // It has its source's settings or, like one not opened yet, none: it is given what that is still to be
                engine.settings.setAwaitsDefaults(copied.name, awaitsDefaults)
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
        let stored: String?
        do {
            stored = try engine.passwords.password(source)
        } catch {
            Self.log.error("A copy's password could not be read: \(error.status, privacy: .public)")
            return .notCopied
        }
        return stored.map { engine.passwords.set(name, $0) } == true ? nil : .notCopied
    }

    /// Forgets what an earlier profile of the name left in the Keychain, as a new profile under it would log in with
    /// it; false if either password could not be removed. A name a profile or its folder has keeps its passwords: they
    /// are that profile's own. Throws if the profiles folder cannot be read to tell.
    func forgetLeftPasswords(_ name: String) throws -> Bool {
        if try taken(name) != nil { return true }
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

    /// Whether an import is being read or written, or waits for its name
    var importBusy: Bool { importState.map { !$0.ended } ?? false }

    /// Profiles' .zips dropped on the start screen, each a copy (`AppFiles.copyDropped`), taken as one another app
    /// opened with Mudlet is, as Android's ProfileFileDrop does: false, and the copies removed, for a drop of more than
    /// one .zip, which takes none, or while another import is being read or written, which the player is told of. Only
    /// a drop's .zips come here, so one .zip dropped with other files is taken, where Android takes none.
    @discardableResult
    func dropped(_ files: [URL]) -> Bool {
        if files.count == 1 {
            if importOpened(files[0]) { return true }
            alert = .dropWhileImporting
        }
        files.forEach(AppFiles.removeCopy)
        return false
    }

    /// Unpacks a file the player picked, for them to name
    func importPicked(_ url: URL) {
        guard !importBusy else { return }
        raiseImport(.unpacking)
        unpack(url) { [weak self] ready in self?.importState = ready }
    }

    /// The file picker could not give the file picked
    func importPickFailed(_ error: any Error) {
        guard !importBusy else { return }
        raiseImport(.failed(Self.why(error)))
    }

    /// Checks a file another app opened with Mudlet, writing nothing, to offer it to the player; false while another
    /// import is being read or written. A picked file waiting for its name is dropped.
    @discardableResult
    func importOpened(_ opened: URL) -> Bool {
        switch importState {
        case nil, .offered: break
        case .ready(let folder, _):
            // Not through nil, which would raise the import's sheet afresh over the one showing
            discard(folder)
        case let state?:
            if !state.ended {
                // Not read now, and not to be: the player opens it again once the import under way has ended
                AppFiles.removeCopy(opened)
                return false
            }
        }
        // Nothing is reading an earlier opened file now, so the copy of it the app holds may go
        releaseOpened()
        let url = AppFiles.adopt(opened, into: files.scratch)
        if AppFiles.isCopy(url) { leftCopy = url }
        raiseImport(.checking)
        let check = UUID()
        checking = check
        let files = files
        Task {
            let checked = await Task.detached { () -> ImportState in
                Self.reading(url) {
                    switch try ProfileArchive.check($0) {
                    case .profile(let contents): .offered(url, contents, try files.folderNames())
                    case .refused(let refusal, let detail): Self.refused(refusal, detail)
                    }
                }
            }.value
            // A check the player dismissed, or one a newer file replaced, has nothing left to say
            guard importState == .checking && checking == check else { return }
            importState = checked
            if case .offered = checked { return }
            releaseOpened()
        }
        return true
    }

    /// Imports the file offered as name, unpacking it with the same checks again, as it may have changed
    func importOffered(_ url: URL, as name: String) {
        importState = .unpacking
        unpack(url) { [weak self] unpacked in
            guard let self else { return }
            releaseOpened()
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
        let refusal: String?
        do {
            refusal = try forgetLeftPasswords(name) ? nil : String(localized: .profileImportPasswordNotCleared(name))
        } catch {
            refusal = Self.why(error)
        }
        if let refusal {
            cancel(folder)
            importState = .failed(refusal)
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
        discard(folder)
    }

    private func discard(_ folder: URL) {
        let files = files
        Task.detached { files.discard(folder) }
    }

    /// Drops a file opened from another app while it is checked or offered, before anything of it is written
    func dismissOpened() {
        switch importState {
        case .checking, .offered:
            checking = nil
            importState = nil
            releaseOpened()
        default: break
        }
    }

    /// Removes the copy of another app's file the import read (`leftCopy`), once nothing will read it again
    private func releaseOpened() {
        if let left = leftCopy { AppFiles.removeCopy(left) }
        leftCopy = nil
    }

    /// Starts an import's sheet, over the screen in front, which keeps it while other sheets cover that
    private func raiseImport(_ state: ImportState) {
        if importState == nil {
            importHost = hosts.last
            replaceAlert(with: .importSheet)
        }
        importState = state
    }

    func forgetEndedImport() {
        if importState?.ended == true { importState = nil }
    }

    private func unpack(_ url: URL, then: @escaping @MainActor (ImportState) -> Void) {
        let files = files
        Task {
            let unpacked = await Task.detached { () -> ImportState in
                Self.reading(url) {
                    let folders = try files.folderNames()
                    return switch try files.unpack($0) {
                    case .folder(let folder): .ready(folder, folders)
                    case .refused(let refusal, let detail): Self.refused(refusal, detail)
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

    /// The refusal the player is told, with the detail, which names what in the file was refused, kept in the log for a
    /// report
    private nonisolated static func refused(_ refusal: ProfileArchive.Refusal, _ detail: String) -> ImportState {
        log.notice("Import refused, \(String(describing: refusal), privacy: .public): \(detail, privacy: .private)")
        return .refused(refusal)
    }

    nonisolated static func why(_ error: any Error) -> String {
        if let problem = error as? ProfileFiles.NameProblem {
            switch problem {
            case .unusable: return String(localized: .profileNameRules)
            case .taken(let name): return String(localized: .profileNameTaken(name))
            }
        }
        // The file system's own words; an engine's refusal is in its English already
        if let cocoa = error as? CocoaError { return cocoa.localizedDescription }
        if let described = (error as? any LocalizedError)?.errorDescription { return described }
        return String(describing: error)
    }
}

/// The question a link to a known address asks
struct LinkQuestion {
    enum Target {
        /// The player's profile of this name
        case profile(String)
        /// Mudlet's game, which the player has yet to add
        case game(ListedGame)
    }

    let link: TelnetLink
    let target: Target
}

/// What the transfers' window presents, each held apart (`ProfileTransfers.hold`)
enum Held: CaseIterable {
    case alert, importSheet, linkDraft
}

/// What the transfers' window tells or asks, one at a time: a newer replaces the one showing
enum TransferAlert {
    case question(LinkQuestion)
    /// A link Mudlet cannot read as a game's address
    case notAnAddress
    /// A file opened while another import is read or written
    case fileWhileImporting
    /// A file dropped on the start screen while another import is read or written
    case dropWhileImporting
    case refused(String)
}

struct LinkDraft: Identifiable {
    let id = UUID()
    let profile: Profile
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
