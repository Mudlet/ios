import Foundation
import MudletCore
import Testing

// The fonts the player added: what is taken, why another is not, and that nothing is left of one that is not
@Suite final class FontStoreTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("font-store-\(UUID().uuidString)", isDirectory: true)
    private var folder: URL { root.appendingPathComponent(FontStore.folderName, isDirectory: true) }
    private var store: FontStore { FontStore(folder: folder) { _ in true } }
    private let vera: Data
    private let ubuntu: Data

    init() throws {
        vera = try CarriedFonts.data("VeraMono")
        ubuntu = try CarriedFonts.data("UbuntuMono-R")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @Test func aFontAddedIsACopyThereOnceHoweverOftenItIsAdded() throws {
        #expect(store.ids() == [])
        let id = try store.add(file(vera))
        // The first bytes of its SHA-256, as Android names it
        #expect(id == "da4281dc7db17a3d")
        #expect(store.ids() == [id])
        #expect(try Data(contentsOf: #require(store.file(id))) == vera)
        #expect(try store.add(file(vera)) == id)
        let other = try store.add(file(ubuntu))
        #expect(Set(store.ids()) == [id, other])

        #expect(store.remove(id))
        #expect(store.ids() == [other])
        #expect(store.remove(id), "one already gone")
    }

    @Test func theFirstAddedIsFirst() throws {
        let first = try store.add(file(vera))
        let second = try store.add(file(ubuntu))
        for (id, seconds) in [(first, 1000.0), (second, 2000.0)] {
            try setDate(of: id, seconds)
        }
        #expect(store.ids() == [first, second])
        try setDate(of: first, 3000)
        #expect(store.ids() == [second, first])
    }

    @Test func aFontAddedAgainMendsItsDamagedCopy() throws {
        let id = try store.add(file(vera))
        try Data("damaged".utf8).write(to: #require(store.file(id)))
        #expect(try store.add(file(vera)) == id)
        #expect(try Data(contentsOf: #require(store.file(id))) == vera)
    }

    @Test func aFileThatIsNoFontADamagedOneAndOneThatCannotBeDrawnInAreRefused() throws {
        try refused(.notAFont, file(Data("You see a brass lantern here.".utf8)))
        try refused(.notAFont, file(Data()))
        try refused(.damaged, file(vera.prefix(vera.count / 2)))
        try refused(.damaged, file(vera), store: FontStore(folder: folder) { _ in false })
        refused(.notCopied, root.appendingPathComponent("gone.ttf"))
    }

    @Test func aFontPastTheLargestIsRefused() throws {
        let source = try file(vera)
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(FontStore.maxBytes + 1))
        refused(.tooLarge, source)
        // One of the largest size gets as far as the trial. Not to its copy, whose name takes half a minute to work out
        // without CryptoKit
        try handle.truncate(atOffset: UInt64(FontStore.maxBytes))
        try handle.close()
        refused(.damaged, source, store: FontStore(folder: folder) { _ in false })
    }

    @Test func onlyAnIdOfItsOwnNamesAFile() throws {
        for id in ["", "../../Preferences/settings", "0123", "0123456789ABCDEF", "0123456789abcdef.font"] {
            #expect(store.file(id) == nil, "\(id)")
        }
        #expect(store.file("0123456789abcdef")?.lastPathComponent == "0123456789abcdef.font")
        // Nor is another file in the folder a font
        _ = try store.add(file(vera))
        try Data("x".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        #expect(store.ids().count == 1)
    }

    private func file(_ font: Data) throws -> URL {
        let url = root.appendingPathComponent(UUID().uuidString + ".ttf")
        try font.write(to: url)
        return url
    }

    private func setDate(of id: String, _ seconds: Double) throws {
        let path = try #require(store.file(id)).path
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: path)
    }

    private func refused(_ why: FontStore.Refusal, _ source: URL, store: FontStore? = nil) {
        #expect(throws: why) { try (store ?? self.store).add(source) }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        #expect(left.isEmpty, "\(why): something of it is left")
    }
}
