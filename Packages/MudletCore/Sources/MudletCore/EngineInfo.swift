import Foundation

/// The Mudlet the engine was built from, as MudletEngineInfo.plist in the app's bundle says: its version as desktop
/// Mudlet shows it, and its commit. The engine's packaging writes the file (scripts/write-engine-info.py) and
/// scripts/fetch-engine.sh puts it beside the engine; an app built without one has empty strings for both.
public struct EngineInfo: Equatable, Sendable {
    public let version: String
    public let commit: String

    public init(version: String, commit: String) {
        self.version = version
        self.commit = commit
    }

    public static let bundled = read(from: Bundle.main.url(forResource: "MudletEngineInfo", withExtension: "plist"))

    public static func read(from url: URL?) -> EngineInfo {
        guard let url, let data = try? Data(contentsOf: url),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return EngineInfo(version: "", commit: "") }
        return EngineInfo(
            version: plist["MudletVersion"] as? String ?? "", commit: plist["MudletCommit"] as? String ?? "")
    }
}
