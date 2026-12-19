#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation

/// Copying the file a script asked for into the game's folder, never over a file already there.
public enum ScriptFiles {
    /// The name of a file the system's picker gives none, or one that is no name.
    public static let unnamed = "file"

    /// displayName as one file's name: its last path part, never empty, "." or "..".
    public static func safeName(_ displayName: String?) -> String {
        let path = (displayName ?? "").replacingOccurrences(of: "\\", with: "/")
        let last = String(path.split(separator: "/", omittingEmptySubsequences: false).last ?? "")
            .replacingOccurrences(of: "\u{0}", with: "")
        let trimmed = kotlinTrim(last)
        return trimmed.isEmpty || trimmed == "." || trimmed == ".." ? unnamed : trimmed
    }

    /// A file in dir that does not exist yet: name, else "stem (2).ext", "stem (3).ext" and so on, as downloads are
    /// named.
    public static func freeFile(_ dir: URL, _ name: String) -> URL {
        let scalars = name.unicodeScalars
        let dot = scalars.lastIndex(of: ".").flatMap { $0 > scalars.startIndex ? $0 : nil } ?? scalars.endIndex
        let stem = String(scalars[..<dot])
        let ext = String(scalars[dot...])
        var file = dir.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = dir.appendingPathComponent("\(stem) (\(n))\(ext)")
            n += 1
        }
        return file
    }

    /// Whether dir is a folder within root, the app's own files, the only place a script's file is copied to.
    public static func inside(_ dir: URL, _ root: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDirectory), isDirectory.boolValue else { return false }
        // Refused where either cannot be resolved: a path's text alone could pass where its links do not
        guard let dirParts = canonical(dir)?.pathComponents, let rootParts = canonical(root)?.pathComponents else {
            return false
        }
        return dirParts.starts(with: rootParts)
    }

    /// Copies what read gives, a chunk at a time until nil, into dir under displayName made safe, whole or not at all,
    /// and returns the file.
    public static func copyInto(_ dir: URL, _ displayName: String?, _ read: () throws -> Data?) throws -> URL {
        let part = dir.appendingPathComponent("pick\(UUID().uuidString).part")
        guard FileManager.default.createFile(atPath: part.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? FileManager.default.removeItem(at: part) }
        let out = try FileHandle(forWritingTo: part)
        do {
            while let chunk = try read() { try out.write(contentsOf: chunk) }
            try out.close()
        } catch {
            try? out.close()
            throw error
        }
        // Not over a file that came meanwhile: the move refuses one
        let file = freeFile(dir, safeName(displayName))
        try FileManager.default.moveItem(at: part, to: file)
        return file
    }

    // java.io.File's canonicalFile, which is realpath: each link followed before the ".." after it, where Darwin's
    // standardizedFileURL takes ".." off the text first, so that root/link/.. would be root wherever link goes
    private static func canonical(_ url: URL) -> URL? {
        guard let resolved = realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }

    // Kotlin's trim(): Char.isWhitespace at either end
    private static func kotlinTrim(_ s: String) -> String {
        let units = Array(s.utf16)
        guard let first = units.firstIndex(where: { !KotlinText.isWhitespace($0) }),
              let last = units.lastIndex(where: { !KotlinText.isWhitespace($0) })
        else { return "" }
        return String(decoding: units[first...last], as: UTF16.self)
    }
}
