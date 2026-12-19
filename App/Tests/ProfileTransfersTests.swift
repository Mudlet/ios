import Foundation
import MudletCore
import MudletCoreTesting
import Testing

@testable import Mudlet

// The profiles' copy, import and opened links over a fake engine, its passwords in memory and its files in a folder
// of the test's own
@MainActor
@Suite final class ProfileTransfersTests {
    private let root = FileManager.default.temporaryDirectory
        .appending(path: "profile-transfers-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let secrets = MemorySecrets()
    private let control: FakeEngineControl
    private let engine: AppEngine
    private let transfers: ProfileTransfers

    init() {
        control = FakeEngineControl(host: nil, profiles: [Profile(name: "Game", host: "game.example", port: 23)])
        engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        transfers = ProfileTransfers(
            engine: engine,
            files: ProfileFiles(
                dataFolder: root.appending(path: "data", directoryHint: .isDirectory),
                scratch: root.appending(path: "scratch", directoryHint: .isDirectory)))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: The passwords a new profile finds

    @Test func aNewNameForgetsThePasswordsAnEarlierProfileOfItLeft() {
        _ = engine.passwords.set("Gone", "secret")
        _ = engine.passwords.set("Gone", "proxy secret", .proxy)

        #expect(transfers.forgetLeftPasswords("gone"))

        #expect(secrets.items.isEmpty)
    }

    @Test func aNameAProfileOrItsFolderHasKeepsItsPasswords() throws {
        try writeFolder("Unlisted")
        _ = engine.passwords.set("Game", "listed")
        _ = engine.passwords.set("Unlisted", "folder's")

        // Either in another case: Mudlet's names ignore it
        #expect(transfers.forgetLeftPasswords("GAME"))
        #expect(transfers.forgetLeftPasswords("unlisted"))

        #expect(try engine.passwords.password("Game") == "listed")
        #expect(try engine.passwords.password("Unlisted") == "folder's")
    }

    @Test func aPasswordThatCannotBeForgottenSaysSo() {
        _ = engine.passwords.set("Gone", "secret")
        secrets.failing = SecretItemsError(status: -25308)

        #expect(!transfers.forgetLeftPasswords("Gone"))
    }

    @Test func profilesThatCannotBeListedForgetNothing() throws {
        _ = engine.passwords.set("Gone", "secret")
        try unreadableProfiles()

        #expect(!transfers.forgetLeftPasswords("Gone"))
        #expect(try engine.passwords.password("Gone") == "secret")
    }

    // MARK: Copy

    @Test func aCopyTakesThePasswordOnlyWhenAskedAndNeverTheProxys() async throws {
        try writeFolder("Game")
        _ = engine.passwords.set("Game", "secret")
        _ = engine.passwords.set("Game", "proxy secret", .proxy)

        transfers.copy("Game", as: "With", kind: .whole, withPassword: true)
        try await settled { self.transfers.copies["Game"] != .running }
        #expect(transfers.copies["Game"] == .done(name: "With", settingsUnreadable: false, passwordTrouble: nil))
        transfers.forgetEndedCopy("Game")
        transfers.copy("Game", as: "Without", kind: .whole, withPassword: false)
        try await settled { self.transfers.copies["Game"] != .running }

        #expect(try engine.passwords.password("With") == "secret")
        #expect(try engine.passwords.password("With", .proxy) == nil)
        #expect(try engine.passwords.password("Without") == nil)
    }

    @Test func aCopyWhosePasswordCannotBeStoredSaysSo() async throws {
        try writeFolder("Game")
        _ = engine.passwords.set("Game", "secret")
        transfers.copy("Game", as: "Copy", kind: .whole, withPassword: true)
        secrets.failing = SecretItemsError(status: -25308)

        try await settled { self.transfers.copies["Game"] != .running }

        #expect(transfers.copies["Game"] == .done(name: "Copy", settingsUnreadable: false, passwordTrouble: .notCopied))
    }

    @Test func aCopyThatIsAlsoWithoutItsSettingsSaysBoth() {
        let both = copyStatus(.done(name: "Copy", settingsUnreadable: true, passwordTrouble: .notCopied))

        #expect(
            both.map { String(localized: $0) }
                == String(localized: .profileCopiedSettingsUnreadablePasswordNotCopied("Copy")))
    }

    // MARK: Import

    @Test func aFileOpenedIsOfferedThenImportedUnderTheNameGiven() async throws {
        let archive = try exported("Game")

        #expect(transfers.importOpened(archive))
        try await settled { self.transfers.importState != .checking }
        guard case .offered(let url, let contents, _) = transfers.importState else {
            Issue.record("not offered: \(String(describing: transfers.importState))")
            return
        }
        #expect(contents.name == "Game")
        transfers.importOffered(url, as: "Imported")
        try await settled { self.transfers.importState?.ended == true }

        #expect(transfers.importState == .done("Imported"))
        #expect(try transfers.takenNames().contains("Imported"))
    }

    @Test func aFileOpenedWhileAnotherIsWrittenIsRefusedAndAnOfferedOneDismissed() async throws {
        let archive = try exported("Game")
        transfers.importOpened(archive)
        try await settled { self.transfers.importState != .checking }
        guard case .offered(let url, _, _) = transfers.importState else {
            Issue.record("not offered")
            return
        }
        transfers.importOffered(url, as: "Imported")

        transfers.opened(archive, games: [])

        #expect(transfers.importBusy)
        try await settled { self.transfers.importState?.ended == true }
        transfers.forgetEndedImport()
        #expect(transfers.importOpened(archive))
        transfers.dismissOpened()
        #expect(transfers.importState == nil)
    }

    @Test func aFileThatIsNoProfileIsRefused() async throws {
        let file = root.appending(path: "not.zip")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("not a zip".utf8).write(to: file)

        transfers.importOpened(file)
        try await settled { self.transfers.importState?.ended == true }

        #expect(transfers.importState == .refused(.notAZip))
    }

    @Test func aPickThatFailsSaysWhy() {
        transfers.importPickFailed(CocoaError(.fileReadNoPermission))

        guard case .failed = transfers.importState else {
            Issue.record("not failed: \(String(describing: transfers.importState))")
            return
        }
    }

    // MARK: Links

    @Test func aLinkToAListedGameAsksThenAddsAndConnectsIt() throws {
        let game = try #require(ListedGames.load().first)
        var shown: [String] = []
        transfers.show = { shown.append($0) }

        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        let question = try #require(transfers.linkQuestion)
        #expect(question.game?.name == game.name)
        transfers.connectLink(question)

        #expect(shown == [game.name])
        #expect(engine.profiles.contains { $0.name == game.name })
    }

    @Test func aLinkToAGameWhoseNameAFolderHasIsRefused() throws {
        let game = try #require(ListedGames.load().first)
        try writeFolder(game.name.uppercased())
        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        let question = try #require(transfers.linkQuestion)

        #expect(transfers.connectLink(question) == nil)

        #expect(transfers.linkRefusal == String(localized: .profileNameTaken(game.name.uppercased())))
        #expect(!engine.profiles.contains { $0.name == game.name })
    }

    @Test func aLinkToAnUnknownAddressOpensANewGamesEditorOverTheScreenInFront() throws {
        let list = UUID()
        let editor = UUID()
        transfers.hostAppeared(list)
        transfers.hostAppeared(editor)

        transfers.opened(try #require(URL(string: "telnet://elsewhere.example:4000")), games: [])

        #expect(transfers.linkDraft?.profile.host == "elsewhere.example")
        #expect(transfers.linkDraftHost == editor)
        // The editor it showed over closing takes the sheet with it: the list shows it again
        transfers.hostGone(editor)
        #expect(transfers.linkDraftHost == list)
    }

    @Test func aLinkMudletCannotReadSaysSo() throws {
        transfers.opened(try #require(URL(string: "telnet://")), games: [])

        #expect(transfers.linkRefused)
    }

    // MARK: Helpers

    private func writeFolder(_ name: String) throws {
        let save = ProfileArchive.folder(in: transfers.files.dataFolder, name: name)
            .appending(path: "current/1.xml")
        try FileManager.default.createDirectory(
            at: save.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("<MudletPackage/>".utf8).write(to: save)
    }

    private func exported(_ name: String) throws -> URL {
        try writeFolder(name)
        return try transfers.files.export(name, on: Date())
    }

    private func unreadableProfiles() throws {
        let profiles = transfers.files.profilesFolder
        try FileManager.default.createDirectory(
            at: profiles.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: profiles)
    }

    /// Waits for the transfers' work off the main actor to come back
    private func settled(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<500 where !done() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(done())
    }
}
