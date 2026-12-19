import Foundation

/// Where a profile's suggestions or pinned commands are kept between runs of the app. Both calls may throw.
public protocol SuggestStore: Sendable {
    /// The saved text, or nil when nothing is saved
    func load() throws -> String?
    /// Replaces the saved text with text: whole, or, when it fails, not at all
    func save(_ text: String) throws
}

/// A SuggestStore in one UTF-8 file, replaced through a temporary file beside it so a failed save leaves the old one
public struct SuggestFile: SuggestStore {
    public let file: URL
    /// Whether iOS's backups and a new phone take the file: not the suggestions, learned from what the player typed
    /// and the game's lines (MudletCore's BackupScope)
    public let backedUp: Bool

    public init(file: URL, backedUp: Bool = true) {
        self.file = file
        self.backedUp = backedUp
    }

    public func load() throws -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        // A malformed byte reads as U+FFFD, as Android's reader does, so it costs its own line alone
        return String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    public func save(_ text: String) throws {
        let dir = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let temporary = dir.appendingPathComponent(file.lastPathComponent + ".tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Data(text.utf8).write(to: temporary)
        #if canImport(Darwin)
            // The mark is the file's, and the old one goes with it: the new file carries its own through the rename
            if !backedUp {
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var marked = temporary
                try marked.setResourceValues(values)
            }
        #endif
        // rename(2) replaces the old file in one step, where FileManager's move refuses an existing one
        guard rename(temporary.path, file.path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path])
        }
    }

    /// Deletes what is saved, if anything is; false if the file is still there
    @discardableResult
    public func delete() -> Bool {
        do {
            try FileManager.default.removeItem(at: file)
            return true
        } catch {
            return !FileManager.default.fileExists(atPath: file.path)
        }
    }

    /// The suggestions' file for profile in dir: its name URL-encoded as Android's URLEncoder encodes it, so any
    /// profile name is one file name, and the same one as on Android
    public static func forProfile(_ dir: URL, _ profile: String) -> SuggestFile {
        named(dir, profile, ".txt", backedUp: false)
    }

    /// The pinned commands' file for profile in dir, beside its suggestions' file
    public static func pinsForProfile(_ dir: URL, _ profile: String) -> SuggestFile {
        named(dir, profile, ".pins", backedUp: true)
    }

    // Each kind ends in its own extension, so no profile's pins are another profile's suggestions ("a.pins" + ".txt")
    private static func named(_ dir: URL, _ profile: String, _ ext: String, backedUp: Bool) -> SuggestFile {
        SuggestFile(file: dir.appendingPathComponent(formEncoded(profile) + ext), backedUp: backedUp)
    }

    /// java.net.URLEncoder.encode(text, "UTF-8"): letters, digits and . - * _ kept, a space as +, every other byte
    /// of its UTF-8 as %XX
    static func formEncoded(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "_"):
                out.unicodeScalars.append(Unicode.Scalar(byte))
            case UInt8(ascii: " "):
                out.append("+")
            default:
                out.append(String(format: "%%%02X", byte))
            }
        }
        return out
    }
}
