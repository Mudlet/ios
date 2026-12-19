import Foundation

/// A map file going to or from the engine, which reads and writes only a whole path in the app's own folders: a map
/// the player picked is copied into folder first, under a name of the app's choosing, and a saved one is written there
/// and then copied out. The picked file is untrusted, so neither its name nor anything in it chooses a path, and a file
/// larger than maxBytes is refused.
public enum MapFileStaging {
    /// Larger than any map a game serves; a file past it is more likely not a map at all
    public static let maxBytes = 256 * 1024 * 1024

    /// Desktop Mudlet's three: its own binary map, its JSON map and the XML map MMP games serve
    public enum Format: String, Sendable, CaseIterable {
        case dat, json, xml

        public var fileExtension: String { rawValue }

        /// The type a document picker and a share sheet offer it as
        public var mimeType: String {
            switch self {
            case .dat: "application/octet-stream"
            case .json: "application/json"
            case .xml: "text/xml"
            }
        }
    }

    public enum Failure: Error, Equatable {
        /// The file is larger than the most, in bytes
        case tooLarge(max: Int)
        /// The file could not be read or written, as the system said
        case io(String)
    }

    // How much of a file's start decides its format where its name does not
    static let headBytes = 64

    /// The folder in the app's caches that map files pass through
    public static func folder(caches: URL) -> URL {
        caches.appendingPathComponent("map-files", isDirectory: true)
    }

    /// The format of a picked file, by its name's extension as desktop's Map settings go by it, else by how its head
    /// begins: { for JSON, < for XML, anything else as Mudlet's binary map
    public static func format(name: String?, head: Data) -> Format {
        if let name, let dot = name.lastIndex(of: "."),
            let format = Format(rawValue: name[name.index(after: dot)...].lowercased())
        {
            return format
        }
        var text = String(decoding: head, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let start = text.drop { $0.isWhitespace }
        if start.hasPrefix("{") { return .json }
        if start.hasPrefix("<") { return .xml }
        return .dat
    }

    /// Where a map of format is staged in folder, the same name each time, as one map file runs at a time
    public static func file(folder: URL, format: Format) -> URL {
        folder.appendingPathComponent("map.\(format.fileExtension)")
    }

    /// Copies input, a picked file whose display name is name, into folder as its format's file, emptying the folder
    /// first, and returns where; throws tooLarge past max, leaving nothing behind
    public static func stageIn(_ input: InputStream, name: String?, folder: URL, max: Int = maxBytes) throws(Failure) -> URL {
        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for old in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                try files.removeItem(at: old)
            }
        } catch {
            throw .io(error.localizedDescription)
        }
        input.open()
        defer { input.close() }
        var head = Data()
        var buffer = [UInt8](repeating: 0, count: headBytes)
        while head.count < headBytes {
            let n = input.read(&buffer, maxLength: headBytes - head.count)
            if n < 0 { throw .io(input.streamError?.localizedDescription ?? "") }
            if n == 0 { break }
            head.append(contentsOf: buffer[0..<n])
        }
        let staged = file(folder: folder, format: format(name: name, head: head))
        guard let output = OutputStream(url: staged, append: false) else { throw .io(staged.path) }
        output.open()
        defer { output.close() }
        do throws(Failure) {
            if head.count > max { throw .tooLarge(max: max) }
            try write(head, to: output)
            try copyCapped(input, to: output, max: max, already: head.count)
        } catch {
            output.close()
            try? files.removeItem(at: staged)
            throw error
        }
        return staged
    }

    /// Copies input to output, throwing tooLarge once more than max bytes have come, already counted before
    public static func copyCapped(_ input: InputStream, to output: OutputStream, max: Int = maxBytes, already: Int = 0) throws(Failure) {
        if input.streamStatus == .notOpen { input.open() }
        if output.streamStatus == .notOpen { output.open() }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var total = already
        while true {
            let n = input.read(&buffer, maxLength: buffer.count)
            if n < 0 { throw .io(input.streamError?.localizedDescription ?? "") }
            if n == 0 { return }
            total += n
            if total > max { throw .tooLarge(max: max) }
            try write(Data(buffer[0..<n]), to: output)
        }
    }

    private static func write(_ data: Data, to output: OutputStream) throws(Failure) {
        var written = 0
        while written < data.count {
            let n = data.withUnsafeBytes { bytes in
                output.write(bytes.baseAddress!.advanced(by: written).assumingMemoryBound(to: UInt8.self), maxLength: data.count - written)
            }
            if n <= 0 { throw .io(output.streamError?.localizedDescription ?? "") }
            written += n
        }
    }
}
