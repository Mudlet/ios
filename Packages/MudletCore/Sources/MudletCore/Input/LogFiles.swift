import Foundation

/// A log of a profile's games, as its folder lists it
public struct LogFile: Sendable, Hashable {
    public var name: String
    public var modified: Date
    /// In bytes
    public var size: Int64

    public init(name: String, modified: Date, size: Int64) {
        self.name = name
        self.modified = modified
        self.size = size
    }

    /// A web page rather than plain text, by the extension Mudlet gives it
    public var isHTML: Bool { name.lowercased().hasSuffix(".html") }
}

/// A profile's logs, which Mudlet writes in the profile's `log` folder: as desktop Mudlet defines them there, the
/// `.html` and `.txt` files, its replays (`.dat`) not among them.
public enum LogFiles {
    private static let extensions = [".html", ".txt"]

    /// The log folder of the profile `profile` in the engine's `profiles` folder, as Android's `LogFiles.folder`: the
    /// profile's own folder is its name unchanged, as `ProfileArchive.folder` and Mudlet name it
    public static func folder(profiles: URL, profile: String) -> URL {
        profiles.appendingPathComponent(profile, isDirectory: true).appendingPathComponent("log", isDirectory: true)
    }

    /// The logs in `folder`, newest first; none for a folder there is not. Mudlet opens `errors.txt` in every profile,
    /// so an empty file is left out.
    public static func list(_ folder: URL) -> [LogFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return sorted(
            files.compactMap { file in
                let name = file.lastPathComponent
                guard extensions.contains(where: { name.lowercased().hasSuffix($0) }),
                    let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                    let size = values.fileSize, size > 0
                else { return nil }
                return LogFile(name: name, modified: values.contentModificationDate ?? .distantPast, size: Int64(size))
            })
    }

    /// Newest first; by name, latest first, where two were last written at once, as Mudlet's dated names sort by date
    public static func sorted(_ logs: [LogFile]) -> [LogFile] {
        logs.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.name > $1.name }
    }

    /// The log `name` in `folder` copied into `into`, in place of the copies made before, as the game may still be
    /// writing to the log: the copy is what was there at the player's tap. Throws if it cannot be read or copied.
    public static func copy(from folder: URL, name: String, into: URL) throws -> URL {
        let source = folder.appending(path: name)
        var isDirectory: ObjCBool = false
        guard !name.isEmpty, !name.contains("/"), name != ".", name != "..",
            FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else { throw CocoaError(.fileReadNoSuchFile) }
        let manager = FileManager.default
        try manager.createDirectory(at: into, withIntermediateDirectories: true)
        for old in try manager.contentsOfDirectory(at: into, includingPropertiesForKeys: nil) { try manager.removeItem(at: old) }
        let copy = into.appending(path: name)
        try manager.copyItem(at: source, to: copy)
        return copy
    }
}
