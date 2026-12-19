import Foundation

/// Files the player gives the game, copied where the engine can read them: a picked document or a dropped one may be
/// another app's, readable only while its grant lasts, and a log folder's file may still be written to as it is shared.
public enum GameFiles {
    /// The replay the player picked, copied into `into` in place of earlier copies, which no replay plays from then
    public static func copyPickedReplay(_ picked: URL, into: URL) throws -> URL {
        try replace(into) { try FileManager.default.copyItem(at: picked, to: $0.appending(path: "replay.dat")) }
        return into.appending(path: "replay.dat")
    }

    /// The saved replay `file` of a profile's log folder, copied into `into` in place of earlier copies, to share
    public static func copySavedReplay(from folder: URL, file: String, into: URL) throws -> URL {
        guard !file.isEmpty, !file.contains("/"), file != ".", file != ".." else { throw CocoaError(.fileReadNoSuchFile) }
        try replace(into) {
            try FileManager.default.copyItem(at: folder.appending(path: file), to: $0.appending(path: file))
        }
        return into.appending(path: file)
    }

    /// Each dropped file, with the name it was dropped under, copied into a folder of its own in `into`, in place of
    /// the copies of earlier drops, whose events have run. A file's `suffix`, of its type, names one with no usable
    /// name (`dropped.<suffix>`), and is added to a name with no suffix, a dotfile's included.
    public static func copyDropped(_ files: [(url: URL, name: String, suffix: String?)], into: URL) throws -> [URL] {
        let names = files.enumerated().map { n, file in
            "\(n)/" + droppedName(file.name, suffix: file.suffix)
        }
        try replace(into) { staging in
            let manager = FileManager.default
            for (n, file) in files.enumerated() {
                let copy = staging.appending(path: names[n])
                try manager.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: file.url, to: copy)
            }
        }
        return names.map { into.appending(path: $0) }
    }

    // packageDrop and the packages that take a drop know a file by its suffix
    static func droppedName(_ name: String, suffix: String?) -> String {
        let last = name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        guard !last.trimmingCharacters(in: .whitespaces).isEmpty, last != ".", last != ".." else {
            return suffix.map { "dropped.\($0)" } ?? "dropped"
        }
        guard let suffix, !last.dropFirst().contains(".") else { return last }
        return "\(last).\(suffix)"
    }

    // The copies are made in a folder beside `folder` before the earlier ones go: what is copied may be one of them,
    // picked or dropped again, and a copy that fails keeps them
    private static func replace(_ folder: URL, fill: (URL) throws -> Void) throws {
        let manager = FileManager.default
        let parent = folder.deletingLastPathComponent()
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        func beside(_ what: String) -> URL {
            let name = ".\(folder.lastPathComponent)-\(what)-\(UUID().uuidString)"
            return parent.appending(path: name, directoryHint: .isDirectory)
        }
        let staging = beside("new")
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        let earlier = manager.fileExists(atPath: folder.path) ? beside("old") : nil
        do {
            try fill(staging)
            if let earlier { try manager.moveItem(at: folder, to: earlier) }
            do {
                try manager.moveItem(at: staging, to: folder)
            } catch {
                if let earlier { try? manager.moveItem(at: earlier, to: folder) }
                throw error
            }
        } catch {
            try? manager.removeItem(at: staging)
            throw error
        }
        if let earlier { try? manager.removeItem(at: earlier) }
    }
}
