import Foundation
import Testing

@testable import MudletCore

// The logs a profile's editor and Game options list, share and delete, from the profile's log folder as Mudlet
// writes it: Android's LogFilesTest
@Suite struct LogFilesTests {
    private let root: URL
    private let folder: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "logs-\(UUID().uuidString)", directoryHint: .isDirectory)
        folder = root.appending(path: "Game/log", directoryHint: .isDirectory)
    }

    private func write(_ name: String, _ text: String, modified: TimeInterval) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: file.path)
    }

    private func removeRoot() { try? FileManager.default.removeItem(at: root) }

    @Test func theLogsAreTheHtmlAndTextFilesNewestFirst() throws {
        defer { removeRoot() }
        try write("2026-11-18#20-00-00.html", "<html>", modified: 2)
        try write("2026-11-19#09-30-00.txt", "Hello", modified: 3)
        try write("2026-11-17.HTML", "<html>", modified: 1)
        try write("2026-11-19#10-00-00.dat", "replay", modified: 4)
        try write("errors.txt", "", modified: 5)
        try FileManager.default.createDirectory(at: folder.appending(path: "old.txt"), withIntermediateDirectories: true)

        let logs = LogFiles.list(folder)
        #expect(logs.map(\.name) == ["2026-11-19#09-30-00.txt", "2026-11-18#20-00-00.html", "2026-11-17.HTML"])
        #expect(logs.first == LogFile(name: "2026-11-19#09-30-00.txt", modified: Date(timeIntervalSince1970: 3), size: 5))
    }

    @Test func aProfilesLogsAreInTheLogFolderOfItsOwnFolder() {
        let profiles = URL(filePath: "/data/mudlet/profiles", directoryHint: .isDirectory)
        #expect(LogFiles.folder(profiles: profiles, profile: "Achaea").path == "/data/mudlet/profiles/Achaea/log")
        #expect(LogFiles.folder(profiles: profiles, profile: "Two Towers").path == "/data/mudlet/profiles/Two Towers/log")
    }

    @Test func aProfileWithoutALogFolderHasNoLogs() {
        #expect(LogFiles.list(folder).isEmpty)
    }

    @Test func logsWrittenAtOnceSortByNameLatestFirst() {
        let logs = [
            LogFile(name: "2026-11-18.txt", modified: Date(timeIntervalSince1970: 7), size: 1),
            LogFile(name: "logfile.txt", modified: Date(timeIntervalSince1970: 1), size: 1),
            LogFile(name: "2026-11-19.txt", modified: Date(timeIntervalSince1970: 7), size: 1),
        ]
        #expect(LogFiles.sorted(logs).map(\.name) == ["2026-11-19.txt", "2026-11-18.txt", "logfile.txt"])
    }

    @Test func anHtmlLogIsAWebPageAndTheOthersPlainText() {
        #expect(LogFile(name: "2026-11-19.html", modified: .distantPast, size: 1).isHTML)
        #expect(LogFile(name: "Raid.HTML", modified: .distantPast, size: 1).isHTML)
        #expect(!LogFile(name: "2026-11-19.txt", modified: .distantPast, size: 1).isHTML)
    }

    @Test func aCopyHoldsTheLogInPlaceOfTheCopiesBefore() throws {
        defer { removeRoot() }
        try write("first.txt", "one", modified: 1)
        try write("second.html", "<p>two</p>", modified: 2)
        let into = root.appending(path: "cache/logs", directoryHint: .isDirectory)

        _ = try LogFiles.copy(from: folder, name: "first.txt", into: into)
        let copy = try LogFiles.copy(from: folder, name: "second.html", into: into)

        #expect(try String(contentsOf: copy, encoding: .utf8) == "<p>two</p>")
        #expect(copy.lastPathComponent == "second.html")
        #expect(try FileManager.default.contentsOfDirectory(atPath: into.path) == ["second.html"], "only the last copy is kept")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "first.txt").path), "the log itself stays")
    }

    @Test func onlyALogInTheFolderIsCopied() throws {
        defer { removeRoot() }
        try write("first.txt", "one", modified: 1)
        try Data("not a log".utf8).write(to: folder.deletingLastPathComponent().appending(path: "settings.txt"))
        let into = root.appending(path: "cache/logs", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        for name in ["../settings.txt", "missing.txt", "..", "", ".", "old"] {
            #expect(throws: (any Error).self, "\"\(name)\" was copied") { try LogFiles.copy(from: folder, name: name, into: into) }
        }
    }

    @Test func aDeletedLogLeavesTheOthers() throws {
        defer { removeRoot() }
        try write("first.txt", "one", modified: 1)
        try write("second.html", "<p>two</p>", modified: 2)

        try LogFiles.delete(from: folder, name: "first.txt")

        #expect(LogFiles.list(folder).map(\.name) == ["second.html"])
    }

    @Test func onlyALogInTheFolderIsDeleted() throws {
        defer { removeRoot() }
        try write("first.txt", "one", modified: 1)
        try write("2026-11-19#10-00-00.dat", "replay", modified: 2)
        try FileManager.default.createDirectory(at: folder.appending(path: "old.txt/inner"), withIntermediateDirectories: true)
        try Data("inner".utf8).write(to: folder.appending(path: "old.txt/inner/inner.txt"))
        let outside = folder.deletingLastPathComponent().appending(path: "settings.txt")
        try Data("not a log".utf8).write(to: outside)
        for name in [
            "../settings.txt", "missing.txt", "..", "", ".", "old.txt", "old.txt/inner/inner.txt",
            "2026-11-19#10-00-00.dat", "/\(outside.path)",
        ] {
            #expect(throws: (any Error).self, "\"\(name)\" was deleted") { try LogFiles.delete(from: folder, name: name) }
        }
        #expect(FileManager.default.fileExists(atPath: outside.path), "a file outside the folder stays")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "old.txt/inner/inner.txt").path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "2026-11-19#10-00-00.dat").path), "a replay is no log")
        #expect(LogFiles.list(folder).map(\.name) == ["first.txt"])
    }
}
