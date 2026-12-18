import Foundation
import Testing
@testable import MudletCore

/// A map file picked by the player, copied in under the app's own name, and its format
struct MapFileStagingTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("map-files-\(UUID().uuidString)")

    @Test func theExtensionChoosesTheFormatAsDesktopsDoesAndElseHowTheFileBegins() {
        let binary = Data([0, 0, 0, 20, 1, 2])
        #expect(MapFileStaging.format(name: "Achaea.JSON", head: binary) == .json)
        #expect(MapFileStaging.format(name: "map.xml", head: binary) == .xml)
        #expect(MapFileStaging.format(name: "map.dat", head: Data("{".utf8)) == .dat)
        #expect(MapFileStaging.format(name: nil, head: Data("\u{FEFF}\n  {\"areas\": []}".utf8)) == .json)
        #expect(MapFileStaging.format(name: "download", head: Data("<?xml version=\"1.0\"?>".utf8)) == .xml)
        #expect(MapFileStaging.format(name: "map.dat.txt", head: binary) == .dat)
        #expect(MapFileStaging.format(name: "", head: Data()) == .dat)
    }

    @Test func aPickedFileIsStagedUnderTheAppsOwnNameWhateverItsNameSays() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = MapFileStaging.folder(caches: root)
        let bytes = Data((0..<200_000).map { UInt8($0 % 251) })
        let staged = try MapFileStaging.stageIn(InputStream(data: bytes), name: "../../Preferences/evil.json", folder: folder)
        #expect(staged == folder.appendingPathComponent("map.json"))
        #expect(try Data(contentsOf: staged) == bytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["map.json"])
        // The next one replaces it, so the folder never holds more than the map file under way
        _ = try MapFileStaging.stageIn(InputStream(data: Data("<map/>".utf8)), name: nil, folder: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["map.xml"])
    }

    @Test func aFileLargerThanTheCapIsRefusedAndLeavesNothing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: MapFileStaging.Failure.tooLarge(max: 10)) {
            try MapFileStaging.copyCapped(InputStream(data: Data(count: 11)), to: OutputStream(toMemory: ()), max: 10)
        }
        try MapFileStaging.copyCapped(InputStream(data: Data(count: 10)), to: OutputStream(toMemory: ()), max: 10)

        let folder = MapFileStaging.folder(caches: root)
        #expect(throws: MapFileStaging.Failure.tooLarge(max: 1000)) {
            try MapFileStaging.stageIn(InputStream(data: Data(repeating: 1, count: 5000)), name: "huge.dat", folder: folder, max: 1000)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("map.dat").path))
        // Nor a file smaller than its head
        #expect(throws: MapFileStaging.Failure.tooLarge(max: 10)) {
            try MapFileStaging.stageIn(InputStream(data: Data(repeating: 1, count: 40)), name: "small.dat", folder: folder, max: 10)
        }
    }
}
