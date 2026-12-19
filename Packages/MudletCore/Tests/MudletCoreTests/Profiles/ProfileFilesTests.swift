import Foundation
import Testing

@testable import MudletCore

// The profile editor's Copy and Export and the profile list's Import on the engine's files: Android's ProfileCopy,
// ProfileExport and ProfileImport
@Suite final class ProfileFilesTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("profile-files-\(UUID().uuidString)", isDirectory: true)
    private lazy var files = ProfileFiles(
        dataFolder: root.appendingPathComponent("data", isDirectory: true),
        scratch: root.appendingPathComponent("caches", isDirectory: true))

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func aCopyIsANewProfileWithAllTheSourceHoldsButItsPassword() throws {
        try write("Game", "current/1.xml", "<MudletPackage/>")
        try write("Game", "url", "game.example")
        try write("Game", "password", "hunter2")

        let copied = try files.copy("Game", as: "Game1", kind: .whole)

        #expect(copied == ProfileFiles.Copied(name: "Game1", unreadableSettings: nil))
        #expect(try files.folderNames() == ["Game", "Game1"])
        #expect(try read("Game1", "url") == "game.example")
        #expect(try read("Game1", "current/1.xml") == "<MudletPackage/>")
        #expect(!exists("Game1", "password"))
        #expect(!exists(staged: "profile-copy"))
    }

    @Test func aSettingsCopyOfAnUnreadableSaveSaysWhy() throws {
        try write("Game", "current/1.xml", "not a save")
        try write("Game", "url", "game.example")

        let copied = try files.copy("Game", as: "Game1", kind: .settingsOnly)

        #expect(copied.unreadableSettings != nil)
        #expect(try read("Game1", "url") == "game.example")
    }

    @Test func aCopyUnderATakenNameIsRefusedAndLeavesNothing() throws {
        try write("Game", "url", "a")
        try write("Other", "url", "b")

        #expect(throws: ProfileFiles.NameProblem.taken("Other")) {
            try self.files.copy("Game", as: "other", kind: .whole)
        }
        #expect(try read("Other", "url") == "b")
        #expect(!exists(staged: "profile-copy"))
    }

    @Test func aCopyIsNeverWrittenOutsideTheProfiles() throws {
        try write("Game", "url", "a")

        #expect(throws: ProfileFiles.NameProblem.unusable) {
            try self.files.copy("Game", as: "../Game", kind: .whole)
        }
        #expect(try files.folderNames() == ["Game"])
    }

    // A profiles folder that cannot be read is not one with no profiles in it, whose every name would look free
    @Test func profilesThatCannotBeListedAreAnError_andNoneYetAreNone() throws {
        #expect(try files.folderNames().isEmpty)
        try FileManager.default.createDirectory(
            at: files.profilesFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: files.profilesFolder)

        #expect(throws: (any Error).self) { try self.files.folderNames() }
    }

    @Test func aCopyOfAProfileWithNoFolderFailsAndLeavesNothing() throws {
        #expect(throws: (any Error).self) { try self.files.copy("Gone", as: "Gone1", kind: .whole) }
        #expect(try files.folderNames().isEmpty)
    }

    @Test func anExportImportsBackAsTheSameProfileUnderANewName() throws {
        try write("Game", "current/1.xml", "<MudletPackage/>")
        try write("Game", "url", "game.example")
        let day = try #require(ISO8601DateFormatter().date(from: "2026-12-19T12:00:00Z"))

        let archive = try files.export("Game", on: day, timeZone: try #require(TimeZone(identifier: "UTC")))
        #expect(archive.lastPathComponent == "Game-2026-12-19.zip")

        guard case .folder(let folder) = try files.unpack(archive) else {
            Issue.record("refused")
            return
        }
        #expect(folder.lastPathComponent == "Game")
        let name = ProfileFiles.importName(folder.lastPathComponent, taken: try files.folderNames())
        #expect(name == "Game1")
        try files.install(folder, as: name)

        #expect(try files.folderNames() == ["Game", "Game1"])
        #expect(try read("Game1", "url") == "game.example")
        #expect(!FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path))
    }

    @Test func aNewExportRemovesTheLastOne() throws {
        try write("Game", "current/1.xml", "<MudletPackage/>")
        let first = try files.export("Game", on: Date())
        let second = try files.export("Game", on: Date())

        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(FileManager.default.fileExists(atPath: second.path))
    }

    @Test func anImportUnderATakenNameIsRefusedAndItsStagingGoes() throws {
        try write("Game", "current/1.xml", "<MudletPackage/>")
        let archive = try files.export("Game", on: Date())
        guard case .folder(let folder) = try files.unpack(archive) else {
            Issue.record("refused")
            return
        }

        #expect(throws: ProfileFiles.NameProblem.taken("Game")) { try self.files.install(folder, as: "GAME") }
        #expect(!FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path))
    }

    @Test func anArchiveThatIsNoProfileIsRefused() throws {
        let notZip = root.appendingPathComponent("not.zip")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: notZip)

        guard case .refused(.notAZip, _) = try files.unpack(notZip) else {
            Issue.record("not refused")
            return
        }
    }

    @Test func theImportDialogOffersTheArchivesNameWhileItIsFree() {
        #expect(ProfileFiles.importName("Game", taken: ["Other"]) == "Game")
        #expect(ProfileFiles.importName("Game2", taken: ["game2"]) == "Game3")
        #expect(ProfileFiles.importName("Gäme", taken: []) == "")
    }

    @Test func aNewNameIsTakenInAnyCaseAndElseMustBeOneMudletMakesAFolderOf() {
        #expect(ProfileFiles.nameProblem("game", among: ["Game"]) == .taken("Game"))
        #expect(ProfileFiles.nameProblem("a/b", among: []) == .unusable)
        #expect(ProfileFiles.nameProblem("Game 2", among: ["Game"]) == nil)
    }

    private func folder(_ profile: String) -> URL {
        ProfileArchive.folder(in: files.dataFolder, name: profile)
    }

    private func write(_ profile: String, _ path: String, _ text: String) throws {
        let url = folder(profile).appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ profile: String, _ path: String) throws -> String {
        String(decoding: try Data(contentsOf: folder(profile).appendingPathComponent(path)), as: UTF8.self)
    }

    private func exists(_ profile: String, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(profile).appendingPathComponent(path).path)
    }

    private func exists(staged name: String) -> Bool {
        FileManager.default.fileExists(atPath: files.scratch.appendingPathComponent(name).path)
    }
}
