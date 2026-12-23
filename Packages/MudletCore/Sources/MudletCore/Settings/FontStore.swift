import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#endif

/// The fonts the player added for the game's text, as Android's `FontStore`: copies in `folder`, each named by its
/// contents, so the same one added again is the one there is. `draws` is iOS's trial of one: whether text can be drawn
/// in it.
public struct FontStore: Sendable {
    /// Why a file was not added.
    public enum Refusal: Error, Sendable, Hashable, CaseIterable {
        case notAFont, damaged, tooLarge, notCopied
    }

    /// The folder in the app's `Application Support`.
    public static let folderName = "fonts"

    /// The largest font taken: the Chinese, Japanese and Korean ones are 10 to 25 MB.
    public static let maxBytes = 32 * 1024 * 1024

    private static let fileExtension = ".font"
    private static let idBytes = 8

    private let folder: URL
    private let draws: @Sendable (Data) -> Bool

    public init(folder: URL, draws: @escaping @Sendable (Data) -> Bool) {
        self.folder = folder
        self.draws = draws
    }

    /// The file of the font `id`, there or not; nil for what is no id, which a restored setting could hold.
    public func file(_ id: String) -> URL? {
        Self.isID(id) ? folder.appendingPathComponent(id + Self.fileExtension) : nil
    }

    /// The ids of the fonts added, the first added first.
    public func ids() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])) ?? []
        return files.compactMap { file -> (id: String, added: Date)? in
            let name = file.lastPathComponent
            guard name.hasSuffix(Self.fileExtension),
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true
            else { return nil }
            let id = String(name.dropLast(Self.fileExtension.count))
            return Self.isID(id) ? (id, values.contentModificationDate ?? .distantPast) : nil
        }
        .sorted { ($0.added, $0.id) < ($1.added, $1.id) }
        .map(\.id)
    }

    /// Tries and copies the font at `source`, and gives its id.
    public func add(_ source: URL) throws(Refusal) -> String {
        let font: Data
        do {
            let handle = try FileHandle(forReadingFrom: source)
            defer { try? handle.close() }
            // One byte more tells a font of the largest size from a larger one
            font = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
        } catch {
            throw .notCopied
        }
        guard font.count <= Self.maxBytes else { throw .tooLarge }
        guard FontFile.startsAsFont(font) else { throw .notAFont }
        guard FontFile(font) != nil, draws(font) else { throw .damaged }
        let id = Self.id(of: font)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Over one of the same contents, which may have been damaged since. Whole or not at all
            try font.write(to: folder.appendingPathComponent(id + Self.fileExtension), options: .atomic)
        } catch {
            throw .notCopied
        }
        return id
    }

    /// Removes the font `id`; whether it is gone.
    public func remove(_ id: String) -> Bool {
        guard let file = file(id) else { return true }
        try? FileManager.default.removeItem(at: file)
        return !FileManager.default.fileExists(atPath: file.path)
    }

    private static func isID(_ id: String) -> Bool {
        id.utf8.count == idBytes * 2 && id.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    // The first bytes of its SHA-256, in hex
    private static func id(of font: Data) -> String {
        #if canImport(CryptoKit)
            let digest = Data(SHA256.hash(data: font))
        #else
            let digest = LinuxSHA256.hash(font)
        #endif
        return digest.prefix(idBytes).map { String(format: "%02x", $0) }.joined()
    }
}
