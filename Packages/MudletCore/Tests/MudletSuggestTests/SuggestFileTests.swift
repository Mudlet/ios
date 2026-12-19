import Foundation
import Testing
@testable import MudletSuggest

final class SuggestFileTests {
    let dir: URL

    init() throws {
        dir = try temporaryDirectory("suggest")
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func whatIsSavedLoadsBack() throws {
        let file = SuggestFile.forProfile(dir.appendingPathComponent("suggest"), "Achaea")
        let s = CommandSuggester()
        s.recordSent("look")
        try file.save(s.save())
        let copy = CommandSuggester()
        let result = try file.load().map(copy.load)
        #expect(result == CommandSuggester.LoadResult(recognised: true, skippedLines: 0))
        #expect(copy.suggest("").items.map(\.text) == ["look"])
        #expect(fileNames(dir.appendingPathComponent("suggest")) == ["Achaea.txt"])
    }

    @Test func theSuggestionsGoInNoBackupAndThePinsDo() {
        // What the player typed and the game's lines stay on the phone: MudletCore's BackupScope
        #expect(!SuggestFile.forProfile(dir, "Achaea").backedUp)
        #expect(SuggestFile.pinsForProfile(dir, "Achaea").backedUp)
        #expect(SuggestFile(file: dir.appendingPathComponent("other")).backedUp)
    }

    @Test func aDamagedByteLosesOnlyItsLine() throws {
        // As Android's reader, which reads a malformed byte as U+FFFD
        let file = SuggestFile.forProfile(dir, "Damaged")
        let s = CommandSuggester()
        s.recordSent("look")
        s.recordSent("north")
        var bytes = Data(s.save().utf8)
        let at = try #require(bytes.range(of: Data("north".utf8)))
        bytes[at.lowerBound] = 0xFF
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try bytes.write(to: file.file)
        let text = try #require(try file.load())
        #expect(text.contains("\u{FFFD}orth"))
        #expect(text.contains("look"))
    }

    @Test func nothingSavedLoadsNothing() throws {
        #expect(try SuggestFile.forProfile(dir, "new").load() == nil)
    }

    @Test func deleteRemovesWhatWasSavedAndNothingSavedIsNoError() throws {
        let file = SuggestFile.forProfile(dir, "Gone")
        try file.save("look")
        #expect(file.delete())
        #expect(!FileManager.default.fileExists(atPath: file.file.path))
        #expect(file.delete(), "nothing saved is nothing left")
    }

    @Test func deleteSaysWhatItCouldNotDelete() throws {
        let file = SuggestFile.forProfile(dir, "Kept")
        // A folder where the file would be, with a file in it that cannot be deleted from a folder that cannot be written
        try FileManager.default.createDirectory(at: file.file, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file.file.appendingPathComponent("inside"))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: file.file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.file.path) }
        // Root may delete it anyway, and then the file is gone, which delete says
        #expect(file.delete() == !FileManager.default.fileExists(atPath: file.file.path))
    }

    @Test func aFailedSaveLeavesTheOldFile() throws {
        let file = SuggestFile.forProfile(dir, "p")
        try file.save("old")
        // The temporary file cannot be written where a folder is in its way
        let blocker = dir.appendingPathComponent("p.txt.tmp/inside")
        try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try file.save("new") }
        #expect(try String(contentsOf: file.file, encoding: .utf8) == "old")
    }

    @Test func aSaveReplacesTheOldFileAndLeavesNoTemporaryOne() throws {
        let file = SuggestFile.forProfile(dir, "p")
        try file.save("old")
        try file.save("new")
        #expect(try file.load() == "new")
        #expect(fileNames(dir) == ["p.txt"])
    }

    @Test func anyProfileNameIsOneFileInTheDirectory() {
        for name in ["a/b", "..", "Ünïcode game", "C:\\x"] {
            let file = SuggestFile.forProfile(dir, name).file
            #expect(file.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path)
            #expect(file.lastPathComponent.hasSuffix(".txt"))
        }
        #expect(SuggestFile.forProfile(dir, "a/b").file.lastPathComponent == "a%2Fb.txt")
        // As java.net.URLEncoder names them on Android
        #expect(SuggestFile.formEncoded("Ünïcode game (2)*~") == "%C3%9Cn%C3%AFcode+game+%282%29*%7E")
    }

    @Test func aDirectoryThatCannotBeMadeFailsTheSave() throws {
        let blocked = dir.appendingPathComponent("blocked")
        try Data("a file".utf8).write(to: blocked)
        #expect(throws: (any Error).self) {
            try SuggestFile.forProfile(blocked.appendingPathComponent("suggest"), "p").save("x")
        }
    }
}
