import Foundation
import Testing

@testable import MudletCore

/// MudletEngineInfo.plist, which the engine build writes (scripts/write-engine-info.py) and the app bundles
struct EngineInfoTests {
    private static func plist(_ contents: Any) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MudletEngineInfo-\(UUID().uuidString).plist")
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0).write(to: url)
        return url
    }

    @Test func readsTheVersionAndTheCommit() throws {
        let url = try Self.plist(["MudletVersion": "5.1.0-dev-6c9a182", "MudletCommit": "6c9a1820f00d"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(EngineInfo.read(from: url) == EngineInfo(version: "5.1.0-dev-6c9a182", commit: "6c9a1820f00d"))
    }

    @Test func noFileIsNeitherVersionNorCommit() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(
            "no-such-\(UUID().uuidString).plist")
        #expect(EngineInfo.read(from: missing) == EngineInfo(version: "", commit: ""))
        #expect(EngineInfo.read(from: nil) == EngineInfo(version: "", commit: ""))
    }

    @Test func aMissingKeyIsEmptyAndTheOtherIsKept() throws {
        let url = try Self.plist(["MudletVersion": "5.1.0"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(EngineInfo.read(from: url) == EngineInfo(version: "5.1.0", commit: ""))
    }

    @Test func aValueOfAnotherTypeIsEmpty() throws {
        let url = try Self.plist(["MudletVersion": 5, "MudletCommit": "abc"])
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(EngineInfo.read(from: url) == EngineInfo(version: "", commit: "abc"))
        let array = try Self.plist(["5.1.0"])
        defer { try? FileManager.default.removeItem(at: array) }
        #expect(EngineInfo.read(from: array) == EngineInfo(version: "", commit: ""))
    }

    @Test func aFileThatIsNoPlistIsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MudletEngineInfo-\(UUID().uuidString).plist")
        try Data("not a plist".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(EngineInfo.read(from: url) == EngineInfo(version: "", commit: ""))
    }
}
