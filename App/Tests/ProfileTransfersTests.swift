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
    private let window = UUID()

    init() {
        control = FakeEngineControl(host: nil, profiles: [Profile(name: "Game", host: "game.example", port: 23)])
        engine = AppEngine(
            passwords: PasswordStore(items: secrets), control: control,
            settings: AppSettings(store: MemorySettingsStore()))
        control.host = engine
        transfers = ProfileTransfers(
            engine: engine, window: window,
            files: ProfileFiles(
                dataFolder: root.appending(path: "data", directoryHint: .isDirectory),
                scratch: root.appending(path: "scratch", directoryHint: .isDirectory)))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: The passwords a new profile finds

    @Test func aNewNameForgetsThePasswordsAnEarlierProfileOfItLeft() throws {
        _ = engine.passwords.set("Gone", "secret")
        _ = engine.passwords.set("Gone", "proxy secret", .proxy)

        #expect(try transfers.forgetLeftPasswords("gone"))

        #expect(secrets.items.isEmpty)
    }

    @Test func aNameAProfileOrItsFolderHasKeepsItsPasswords() throws {
        try writeFolder("Unlisted")
        _ = engine.passwords.set("Game", "listed")
        _ = engine.passwords.set("Unlisted", "folder's")

        // Either in another case: Mudlet's names ignore it
        #expect(try transfers.forgetLeftPasswords("GAME"))
        #expect(try transfers.forgetLeftPasswords("unlisted"))

        #expect(try engine.passwords.password("Game") == "listed")
        #expect(try engine.passwords.password("Unlisted") == "folder's")
    }

    @Test func aPasswordThatCannotBeForgottenSaysSo() throws {
        _ = engine.passwords.set("Gone", "secret")
        secrets.failing = SecretItemsError(status: -25308)

        #expect(try !transfers.forgetLeftPasswords("Gone"))
    }

    @Test func profilesThatCannotBeListedForgetNothing() throws {
        _ = engine.passwords.set("Gone", "secret")
        try unreadableProfiles()

        #expect(throws: (any Error).self) { try self.transfers.forgetLeftPasswords("Gone") }
        #expect(try engine.passwords.password("Gone") == "secret")
    }

    // MARK: Copy

    @Test func aCopyTakesThePasswordOnlyWhenAskedAndNeverTheProxys() async throws {
        try writeFolder("Game")
        _ = engine.passwords.set("Game", "secret")
        _ = engine.passwords.set("Game", "proxy secret", .proxy)
        // Left by earlier profiles of the copies' names
        _ = engine.passwords.set("With", "left", .proxy)
        _ = engine.passwords.set("Without", "left")
        _ = engine.passwords.set("Without", "left", .proxy)

        transfers.copy("Game", as: "With", kind: .whole, withPassword: true)
        try await settled { self.transfers.copies["Game"] != .running }
        #expect(transfers.copies["Game"] == .done(name: "With", settingsUnreadable: false, passwordTrouble: nil))
        transfers.forgetEndedCopy("Game")
        transfers.copy("Game", as: "Without", kind: .whole, withPassword: false)
        try await settled { self.transfers.copies["Game"] != .running }

        #expect(try engine.passwords.password("With") == "secret")
        #expect(try engine.passwords.password("With", .proxy) == nil)
        #expect(try engine.passwords.password("Without") == nil)
        #expect(try engine.passwords.password("Without", .proxy) == nil)
    }

    @Test func aCopyOfAGameNotOpenedYetAwaitsTheAppsSettingsAsItDoes() async throws {
        try writeFolder("Game")
        engine.settings.setAwaitsDefaults("Game", true)
        transfers.copy("Game", as: "Copy", kind: .whole, withPassword: false)
        // Given them as it is opened meanwhile, which the copy is not
        engine.settings.setAwaitsDefaults("Game", false)
        try await settled { self.transfers.copies["Game"] != .running }
        #expect(transfers.copies["Game"] == .done(name: "Copy", settingsUnreadable: false, passwordTrouble: nil))
        #expect(engine.settings.awaitsDefaults("Copy"))
        transfers.forgetEndedCopy("Game")
        transfers.copy("Game", as: "Another", kind: .whole, withPassword: false)
        try await settled { self.transfers.copies["Game"] != .running }
        #expect(!engine.settings.awaitsDefaults("Another"))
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
        _ = engine.passwords.set("Imported", "left")
        _ = engine.passwords.set("Imported", "left", .proxy)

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
        #expect(secrets.items.isEmpty)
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

        guard case .fileWhileImporting = transfers.alert else {
            Issue.record("not told: \(String(describing: transfers.alert))")
            return
        }
        try await settled { self.transfers.importState?.ended == true }
        transfers.forgetEndedImport()
        #expect(transfers.importOpened(archive))
        transfers.dismissOpened()
        #expect(transfers.importState == nil)
        // The dismissed file's check, coming back late, says nothing over a newer file's
        let other = try exported("Other")
        transfers.importOpened(other)
        try await settled { self.transfers.importState != .checking }
        guard case .offered(_, let contents, _) = transfers.importState else {
            Issue.record("not offered")
            return
        }
        #expect(contents.name == "Other")
    }

    // MARK: A drop

    @Test func aDroppedFileIsOfferedAndItsCopyGoesOnceDismissed() async throws {
        let copy = try AppFiles.copyDropped(try exported("Game"))

        #expect(transfers.dropped([copy]))
        try await settled { self.transfers.importState != .checking }
        guard case .offered(_, let contents, _) = transfers.importState else {
            Issue.record("not offered: \(String(describing: transfers.importState))")
            return
        }
        #expect(contents.name == "Game")
        transfers.dismissOpened()
        #expect(!FileManager.default.fileExists(atPath: copy.deletingLastPathComponent().path))
    }

    @Test func aDropOfMoreThanOneFileTakesNone() throws {
        let copies = [try AppFiles.copyDropped(try exported("Game")), try AppFiles.copyDropped(try exported("Other"))]

        #expect(!transfers.dropped(copies))
        #expect(transfers.importState == nil)
        #expect(transfers.alert == nil)
        #expect(copies.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func aDropWhileAnotherIsWrittenIsRefusedAndSaysSo() async throws {
        let archive = try exported("Game")
        transfers.importOpened(archive)
        try await settled { self.transfers.importState != .checking }
        guard case .offered(let url, _, _) = transfers.importState else {
            Issue.record("not offered")
            return
        }
        transfers.importOffered(url, as: "Imported")
        let copy = try AppFiles.copyDropped(archive)

        #expect(!transfers.dropped([copy]))

        guard case .dropWhileImporting = transfers.alert else {
            Issue.record("not told: \(String(describing: transfers.alert))")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        try await settled { self.transfers.importState?.ended == true }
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

    @Test func profilesThatCannotBeListedFailAnImportAndInstallNothing() async throws {
        let archive = try exported("Game")
        transfers.importPicked(archive)
        try await settled { self.transfers.importState != .unpacking }
        guard case .ready(let folder, _) = transfers.importState else {
            Issue.record("not ready: \(String(describing: transfers.importState))")
            return
        }
        try FileManager.default.removeItem(at: transfers.files.profilesFolder)
        try unreadableProfiles()
        _ = engine.passwords.set("Imported", "left")

        transfers.install(folder, as: "Imported")

        guard case .failed = transfers.importState else {
            Issue.record("not failed: \(String(describing: transfers.importState))")
            return
        }
        #expect(try engine.passwords.password("Imported") == "left")
    }

    // The window is up only while it holds something, as it takes every touch
    @Test func nothingIsHeldOnceEachEnds() async throws {
        let archive = try exported("Game")
        transfers.importOpened(archive)
        #expect(transfers.presenting)
        transfers.dismissOpened()
        #expect(!transfers.presenting)

        transfers.importPickFailed(CocoaError(.fileReadNoPermission))
        transfers.forgetEndedImport()
        #expect(!transfers.presenting)

        transfers.opened(try #require(URL(string: "telnet://elsewhere.example:4000")), games: [])
        transfers.linkDraftClosed()
        #expect(!transfers.presenting)

        transfers.opened(try #require(URL(string: "telnet://")), games: [])
        transfers.alert = nil
        #expect(!transfers.presenting)

        transfers.importPicked(archive)
        try await settled { self.transfers.importState != .unpacking }
        transfers.opened(try #require(URL(string: "telnet://")), games: [])
        transfers.dropUnshown()
        #expect(!transfers.presenting)
    }

    // Its screen cannot present a sheet over an alert, which would hold the window up with nothing on it
    @Test func aSheetRaisedReplacesTheAlertShowing() async throws {
        transfers.opened(try #require(URL(string: "telnet://")), games: [])
        transfers.opened(try #require(URL(string: "telnet://elsewhere.example:4000")), games: [])
        #expect(transfers.alert == nil)
        // Not in the update that dismisses the alert, which SwiftUI would drop it from
        #expect(transfers.holding == [.linkDraft])
        try await settled { self.transfers.holding.isEmpty }
        transfers.linkDraftClosed()

        transfers.opened(try #require(URL(string: "telnet://")), games: [])
        transfers.importPickFailed(CocoaError(.fileReadNoPermission))
        #expect(transfers.alert == nil)
    }

    // An earlier hold's end would present again what a later one holds back, while what it replaces still goes
    @Test func aLaterHoldOutlastsAnEarlier() async throws {
        transfers.hold([.alert, .importSheet], for: .milliseconds(100))
        transfers.hold([.alert], for: .milliseconds(1500))
        try await settled { !self.transfers.holding.contains(.importSheet) }
        #expect(transfers.holding == [.alert])
        try await settled { self.transfers.holding.isEmpty }
    }

    // MARK: Links

    @Test func aLinkToAListedGameAsksThenAddsAndConnectsIt() throws {
        let game = try #require(ListedGames.load().first)
        var shown: [String] = []
        transfers.show = { shown.append($0) }

        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        _ = engine.passwords.set(game.name, "left")
        let question = try linkQuestion()
        guard case .game(let asked) = question.target else {
            Issue.record("not the game: \(question.target)")
            return
        }
        #expect(asked.name == game.name)
        transfers.connectLink(question)

        #expect(engine.shown?.name == game.name)
        #expect(shown.isEmpty, "a game the link opened is no switch")
        #expect(transfers.linkShown == 1)
        #expect(engine.profiles.contains { $0.name == game.name })
        #expect(try engine.passwords.password(game.name) == nil)
    }

    @Test func aLinkToAGameWhoseNameAFolderHasIsRefused() throws {
        let game = try #require(ListedGames.load().first)
        try writeFolder(game.name.uppercased())
        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        let question = try linkQuestion()

        #expect(transfers.connectLink(question) == nil)

        guard case .refused(let why) = transfers.alert else {
            Issue.record("not refused: \(String(describing: transfers.alert))")
            return
        }
        #expect(why == String(localized: .profileNameTaken(game.name.uppercased())))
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
        // Once the editor it showed over closes, the screen under that presents it
        transfers.hostGone(editor)
        #expect(transfers.linkDraftHost == list)
    }

    // Not in the update that closes the editor up, which SwiftUI would drop it from
    @Test func aNewerLinksEditorReplacesTheOneUpOnceThatHasGone() async throws {
        transfers.opened(try #require(URL(string: "telnet://elsewhere.example:4000")), games: [])
        transfers.opened(try #require(URL(string: "telnet://other.example:23")), games: [])

        #expect(transfers.holding == [.linkDraft])
        try await settled { self.transfers.holding.isEmpty }
        #expect(transfers.linkDraft?.profile.host == "other.example")
    }

    @Test func aLinkMudletCannotReadSaysSo() throws {
        transfers.opened(try #require(URL(string: "telnet://")), games: [])

        guard case .notAnAddress = transfers.alert else {
            Issue.record("not refused: \(String(describing: transfers.alert))")
            return
        }
    }

    @Test func aLinkToAProfileConnectsItWithoutSavingAnything() throws {
        transfers.opened(try #require(URL(string: "telnet://game.example:23")), games: [])
        let question = try linkQuestion()
        guard case .profile("Game") = question.target else {
            Issue.record("not the profile: \(question.target)")
            return
        }

        var shownBySwitch: [String] = []
        transfers.show = { shownBySwitch.append($0) }
        #expect(transfers.connectLink(question) == "Game")
        #expect(engine.profiles.map(\.name) == ["Game"])
        #expect(engine.shown?.name == "Game")
        #expect(engine.shown?.window == window)
        #expect(shownBySwitch.isEmpty, "a game the link opened is no switch")
    }

    // The live engine tells profileOpened after the connect returns: what covers the list goes all the same, and the
    // game is shown then, in the link's window alone
    @Test func aLinkToAProfileTheEngineOpensLaterIsShownInItsWindow() throws {
        control.host = nil
        transfers.opened(try #require(URL(string: "telnet://game.example:23")), games: [])
        let question = try linkQuestion()
        var shownBySwitch: [String] = []
        transfers.show = { shownBySwitch.append($0) }

        #expect(transfers.connectLink(question) == "Game")
        #expect(transfers.linkShown == 1)
        #expect(engine.shown == nil)
        #expect(shownBySwitch.isEmpty)

        let session = try #require(control.session("Game"))
        control.host = engine
        _ = engine.profileOpened("Game", session: session, state: .starting, passwordGiven: false)
        #expect(engine.shown?.name == "Game")
        #expect(engine.shown?.window == window)
    }

    @Test func aLinkToAnOpenGameShowsItAsASwitch() throws {
        try engine.connect("Game")
        transfers.opened(try #require(URL(string: "telnet://game.example:23")), games: [])
        let question = try linkQuestion()
        var shownBySwitch: [String] = []
        transfers.show = { shownBySwitch.append($0) }

        #expect(transfers.connectLink(question) == "Game")
        #expect(shownBySwitch == ["Game"])
        #expect(transfers.linkShown == 1)
    }

    @Test func aLinkToAnOpenGameWhoseConnectionEndedConnectsItAgain() throws {
        let game = try #require(try engine.connect("Game"))
        game.disconnect()
        transfers.opened(try #require(URL(string: "telnet://game.example:23")), games: [])
        #expect(transfers.connectLink(try linkQuestion()) == "Game")
        #expect(game.connection == .connected)
    }

    @Test func aLinkToAGameThatClosesOpensItOnceClosed() throws {
        let first = try #require(try engine.connect("Game"))
        engine.profileState("Game", state: .closing)
        transfers.opened(try #require(URL(string: "telnet://game.example:23")), games: [])
        #expect(transfers.connectLink(try linkQuestion()) == "Game")
        #expect(first.connection == .connected, "left to its close")
        try engine.control.closeProfile("Game")
        let again = try #require(engine.game("Game"))
        #expect(again !== first && again.connection == .connected)
    }

    @Test func aLinkToAGameThereIsNoRoomForAddsNothing() throws {
        let game = try #require(ListedGames.load().first)
        for number in 1...OpenGames.most {
            try engine.save(Profile(name: "Open \(number)", host: "open.example", port: number), password: nil)
            try engine.connect("Open \(number)")
        }
        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        #expect(transfers.connectLink(try linkQuestion()) == nil)
        #expect(engine.profile(named: game.name) == nil)
    }

    @Test func aLinkToAGameAddedMeanwhileAtAnotherAddressIsRefused() throws {
        let game = try #require(ListedGames.load().first)
        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        let question = try linkQuestion()
        try engine.save(Profile(name: game.name, host: "elsewhere.example", port: 23), password: nil)

        #expect(transfers.connectLink(question) == nil)

        guard case .refused = transfers.alert else {
            Issue.record("not refused: \(String(describing: transfers.alert))")
            return
        }
    }

    @Test func aLinkWhoseLeftPasswordCannotBeForgottenAddsNothing() throws {
        let game = try #require(ListedGames.load().first)
        _ = engine.passwords.set(game.name, "left")
        transfers.opened(try #require(URL(string: "telnet://\(game.host):\(game.port)")), games: [game])
        let question = try linkQuestion()
        secrets.failing = SecretItemsError(status: -25308)

        #expect(transfers.connectLink(question) == nil)

        #expect(!engine.profiles.contains { $0.name == game.name })
    }

    // MARK: The inbox

    @Test func onlyAFileInTheInboxIsTheAppsToRemove() throws {
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let opened = inbox.appending(path: "profile-\(UUID().uuidString).zip")
        try Data().write(to: opened)
        let elsewhere = root.appending(path: "profile.zip")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: elsewhere)

        AppFiles.removeCopy(opened)
        AppFiles.removeCopy(elsewhere)

        #expect(!FileManager.default.fileExists(atPath: opened.path))
        #expect(FileManager.default.fileExists(atPath: elsewhere.path))
    }

    @Test func aFileOpenedWhileAnotherIsWrittenLeavesNothingInTheInbox() async throws {
        let archive = try exported("Game")
        transfers.importOpened(archive)
        try await settled { self.transfers.importState != .checking }
        guard case .offered(let url, _, _) = transfers.importState else {
            Issue.record("not offered")
            return
        }
        transfers.importOffered(url, as: "Imported")
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let opened = inbox.appending(path: "profile-\(UUID().uuidString).zip")
        try FileManager.default.copyItem(at: archive, to: opened)

        #expect(!transfers.importOpened(opened))

        #expect(!FileManager.default.fileExists(atPath: opened.path))
    }

    // MARK: Helpers

    private func linkQuestion() throws -> LinkQuestion {
        guard case .question(let question) = transfers.alert else {
            throw Unexpected(alert: String(describing: transfers.alert))
        }
        return question
    }

    private struct Unexpected: Error {
        let alert: String
    }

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
