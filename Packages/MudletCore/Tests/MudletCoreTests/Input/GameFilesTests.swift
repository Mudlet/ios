import Foundation
import Testing

@testable import MudletCore

// Replays and dropped files copied where the engine reads them: Android's ReplayFiles, ReplayShare and DroppedFiles,
// which ReplayPlaybackTest, ReplayRecordingTest and main_console_drop try on the device
@Suite struct GameFilesTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "game-files-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func file(_ path: String, _ text: String) throws -> URL {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
    private func list(_ url: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }

    @Test func aPickedReplayIsCopiedInPlaceOfTheOneBefore() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/played-replays", directoryHint: .isDirectory)
        _ = try GameFiles.copyPickedReplay(try file("picked/old.dat", "old"), into: into)
        let copy = try GameFiles.copyPickedReplay(try file("picked/Raid night.dat", "new"), into: into)
        #expect(copy.lastPathComponent == "replay.dat", "the engine is given a path of the app's own naming")
        #expect(try read(copy) == "new")
        #expect(try list(into) == ["replay.dat"])
    }

    @Test func aPickedReplayThatCannotBeReadThrows() {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: (any Error).self) {
            try GameFiles.copyPickedReplay(root.appending(path: "missing.dat"), into: root.appending(path: "cache", directoryHint: .isDirectory))
        }
    }

    @Test func theEarlierCopyPickedAgainIsKept() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/played-replays", directoryHint: .isDirectory)
        let earlier = try GameFiles.copyPickedReplay(try file("picked/old.dat", "old"), into: into)
        let copy = try GameFiles.copyPickedReplay(earlier, into: into)
        #expect(try read(copy) == "old")
        #expect(try list(into) == ["replay.dat"])
        #expect(try list(root.appending(path: "cache")) == ["played-replays"], "no folder is left beside it")
    }

    @Test func aPickedReplayThatCannotBeReadKeepsTheOneBefore() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/played-replays", directoryHint: .isDirectory)
        let earlier = try GameFiles.copyPickedReplay(try file("picked/old.dat", "old"), into: into)
        #expect(throws: (any Error).self) {
            try GameFiles.copyPickedReplay(root.appending(path: "missing.dat"), into: into)
        }
        #expect(try read(earlier) == "old")
        #expect(try list(root.appending(path: "cache")) == ["played-replays"])
    }

    @Test func aSavedReplayIsCopiedToShareUnderItsOwnName() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let log = root.appending(path: "Game/log", directoryHint: .isDirectory)
        _ = try file("Game/log/2026-11-19#10-00-00.dat", "one")
        _ = try file("Game/log/2026-11-20#10-00-00.dat", "two")
        let into = root.appending(path: "cache/replays", directoryHint: .isDirectory)
        _ = try GameFiles.copySavedReplay(from: log, file: "2026-11-19#10-00-00.dat", into: into)
        let copy = try GameFiles.copySavedReplay(from: log, file: "2026-11-20#10-00-00.dat", into: into)
        #expect(try read(copy) == "two")
        #expect(try list(into) == ["2026-11-20#10-00-00.dat"], "only the last copy is kept")
        #expect(throws: (any Error).self, "only a file in the log folder") {
            try GameFiles.copySavedReplay(from: log, file: "../settings.dat", into: into)
        }
    }

    @Test func droppedFilesEachGetAFolderOfTheirOwnUnderTheirNames() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/dropped-files", directoryHint: .isDirectory)
        _ = try GameFiles.copyDropped([(try file("a/earlier.txt", "x"), "earlier.txt", nil)], into: into)
        let copies = try GameFiles.copyDropped(
            [(try file("a/pkg.mpackage", "p"), "pkg.mpackage", nil), (try file("b/pkg.mpackage", "q"), "pkg.mpackage", nil)], into: into)
        #expect(copies.map { $0.path } == [into.appending(path: "0/pkg.mpackage").path, into.appending(path: "1/pkg.mpackage").path])
        #expect(try copies.map(read) == ["p", "q"], "two of one name do not overwrite each other")
        #expect(try list(into) == ["0", "1"], "the copies of the drop before are gone")
    }

    @Test func anEarlierDropDroppedAgainIsCopied() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/dropped-files", directoryHint: .isDirectory)
        let notes = try file("a/notes.txt", "n")
        let earlier = try GameFiles.copyDropped([(notes, "notes.txt", nil)], into: into)
        let copies = try GameFiles.copyDropped([(earlier[0], "notes.txt", nil)], into: into)
        #expect(try copies.map(read) == ["n"])
        #expect(try list(into) == ["0"])
    }

    @Test func aDroppedFileWithNoUsableNameIsNamedForItsType() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/dropped-files", directoryHint: .isDirectory)
        let copies = try GameFiles.copyDropped(
            [(try file("a/x", "1"), "..", "xml"), (try file("a/y", "2"), "", nil), (try file("a/z", "3"), "folder/map.dat", nil)],
            into: into)
        #expect(copies.map(\.lastPathComponent) == ["dropped.xml", "dropped", "map.dat"])
    }

    @Test func aDroppedFileNamedWithNoSuffixGetsItsTypes() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let into = root.appending(path: "cache/dropped-files", directoryHint: .isDirectory)
        let copies = try GameFiles.copyDropped(
            [(try file("a/x", "1"), "IMG_0001", "jpeg"), (try file("a/y", "2"), "notes", nil), (try file("a/z", "3"), "map.dat", "xml")],
            into: into)
        #expect(copies.map(\.lastPathComponent) == ["IMG_0001.jpeg", "notes", "map.dat"])
        #expect(GameFiles.droppedName(".profile", suffix: "txt") == ".profile.txt", "a dotfile's name has no suffix")
        #expect(GameFiles.droppedName("v1.2 notes", suffix: "txt") == "v1.2 notes")
    }
}
