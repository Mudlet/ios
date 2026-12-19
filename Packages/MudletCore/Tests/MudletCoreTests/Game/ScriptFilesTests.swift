import Foundation
import Testing
@testable import MudletCore

/// Copying the file a script asked for into the game's folder
struct ScriptFilesTests {
    private struct Gone: Error {}

    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("scriptfiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: folder) }

    private func newFolder(_ name: String) throws -> URL {
        let dir = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ text: String, _ file: URL) throws { try Data(text.utf8).write(to: file) }

    private func text(_ file: URL) throws -> String { String(decoding: try Data(contentsOf: file), as: UTF8.self) }

    // The chunks of data, one a call, then nil
    private func chunks(_ data: Data, _ size: Int = 65_536) -> () throws -> Data? {
        var at = 0
        return {
            if at >= data.count { return nil }
            defer { at += size }
            return data.subdata(in: at..<min(at + size, data.count))
        }
    }

    @Test func aNameIsOneFilesNameNeverAPath() {
        defer { cleanUp() }
        #expect(ScriptFiles.safeName("map.dat") == "map.dat")
        #expect(ScriptFiles.safeName("../../map.dat") == "map.dat")
        #expect(ScriptFiles.safeName("C:\\x\\evil.lua") == "evil.lua")
        #expect(ScriptFiles.safeName(" a\u{0}b ") == "ab")
        for none in [nil, "", "  ", ".", "..", "dir/", "/.."] as [String?] {
            #expect(ScriptFiles.safeName(none) == ScriptFiles.unnamed)
        }
    }

    @Test func aFileAlreadyThereIsNeverReplaced() throws {
        defer { cleanUp() }
        let dir = folder
        try write("old", dir.appendingPathComponent("map.dat"))
        try write("old", dir.appendingPathComponent("map (2).dat"))
        let copied = try ScriptFiles.copyInto(dir, "map.dat", chunks(Data("new".utf8)))
        #expect(copied.lastPathComponent == "map (3).dat")
        #expect(try text(copied) == "new")
        #expect(try text(dir.appendingPathComponent("map.dat")) == "old")
        try write("old", dir.appendingPathComponent("notes"))
        #expect(ScriptFiles.freeFile(dir, "notes").lastPathComponent == "notes (2)")
        #expect(ScriptFiles.freeFile(dir, ".profile").lastPathComponent == ".profile")
    }

    @Test func aCopyIsWholeOrNotThere() throws {
        defer { cleanUp() }
        let dir = folder
        let bytes = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) })
        #expect(try Data(contentsOf: ScriptFiles.copyInto(dir, "big.bin", chunks(bytes))) == bytes)
        var left = 3
        let broken: () throws -> Data? = {
            left -= 1
            if left < 0 { throw Gone() }
            return Data(repeating: 1, count: 4_000)
        }
        #expect(throws: Gone.self, "a broken stream was copied") { try ScriptFiles.copyInto(dir, "half.bin", broken) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["big.bin"])
    }

    @Test func onlyAFolderInTheAppsOwnFilesTakesOne() throws {
        defer { cleanUp() }
        let root = try newFolder("files")
        let game = root.appendingPathComponent("mudlet/profiles/Game")
        try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
        #expect(ScriptFiles.inside(game, root))
        #expect(ScriptFiles.inside(root, root))
        let elsewhere = game.appendingPathComponent("../../../../elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        #expect(!ScriptFiles.inside(elsewhere, root))
        #expect(!ScriptFiles.inside(try newFolder("files2"), root))
        #expect(!ScriptFiles.inside(game.appendingPathComponent("missing"), root))
        let file = game.appendingPathComponent("a.txt")
        try write("", file)
        #expect(!ScriptFiles.inside(file, root))
    }

    @Test func aLinkIsFollowedBeforeItsParentIsTaken() throws {
        // As realpath and java.io.File's canonicalFile: root/link/.. is the parent of where the link goes, outside
        defer { cleanUp() }
        let root = try newFolder("files")
        let outside = try newFolder("outside/sub")
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        #expect(ScriptFiles.inside(link, root) == false)
        #expect(!ScriptFiles.inside(link.appendingPathComponent(".."), root))
    }

}
