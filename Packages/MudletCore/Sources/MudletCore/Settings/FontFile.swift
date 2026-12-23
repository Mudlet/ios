import Foundation

/// A `.ttf` or `.otf` font, as far as its tables say, as Android's `FontFile`: that it is one, whole, and its `name`;
/// nil for one without a name.
public struct FontFile: Sendable {
    public let name: String?

    private static let trueType: UInt32 = 0x0001_0000
    private static let headMagic: UInt32 = 0x5F0F_3CF5
    private static let tableRecord = 16
    private static let nameRecord = 12
    private static let longestName = 60

    // The name table's ids
    private static let family = 1
    private static let style = 2
    private static let typographicFamily = 16
    private static let typographicStyle = 17

    // What a font calls its plain style
    private static let plain: Set<String> = ["regular", "roman", "book", "normal"]

    private static let mac = 1
    private static let windows = 3
    private static let english = 0x409

    // What drawing any text needs, but for the outlines, which are either glyf's or CFF's
    private static let needed: Set<String> = ["cmap", "head", "hhea", "hmtx", "maxp"]

    // The start of a font: its version, and an old Mac's
    private static let versions: Set<UInt32> = [trueType, tag("OTTO"), tag("true")]

    private static func tag(_ name: String) -> UInt32 { name.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    /// Whether the first bytes say it is a font, whole or damaged.
    public static func startsAsFont(_ font: Data) -> Bool { Bytes(font).uint32(0).map(versions.contains) ?? false }

    /// The font, or nil for what is none, is cut short or lacks what drawing needs.
    public init?(_ font: Data) {
        guard let tables = Self.tables(Bytes(font)) else { return nil }
        name = tables["name"].flatMap { Self.name(in: $0) }
    }

    private static func tables(_ font: Bytes) -> [String: Bytes]? {
        guard let version = font.uint32(0), versions.contains(version), let count = font.uint16(4) else { return nil }
        var tables: [String: Bytes] = [:]
        for record in stride(from: 12, to: 12 + tableRecord * count, by: tableRecord) {
            guard let tag = font.part(record, 4), let offset = font.uint32(record + 8),
                let length = font.uint32(record + 12), let table = font.part(Int(offset), Int(length))
            else { return nil }
            tables[String(decoding: tag.data, as: UTF8.self)] = table
        }
        let outlines = (tables["glyf"] != nil && tables["loca"] != nil) || tables["CFF "] != nil || tables["CFF2"] != nil
        guard outlines, needed.isSubset(of: tables.keys), let head = tables["head"], head.uint32(12) == headMagic,
            let unitsPerEm = head.uint16(18), (16...16384).contains(unitsPerEm)
        else { return nil }
        return tables
    }

    // The family's name, and its style where that is not the plain one: as the font's own list in English has them,
    // else in the first language it has them in. nil where an offset points past the table
    private static func name(in table: Bytes) -> String? {
        guard let count = table.uint16(2), let texts = table.uint16(4) else { return nil }
        var names: [Int: String] = [:]
        var inEnglish: Set<Int> = []
        for record in stride(from: 6, to: 6 + nameRecord * count, by: nameRecord) {
            guard let platform = table.uint16(record), let language = table.uint16(record + 4),
                let id = table.uint16(record + 6), let length = table.uint16(record + 8),
                let offset = table.uint16(record + 10)
            else { return nil }
            let best = platform == windows && language == english
            guard [family, style, typographicFamily, typographicStyle].contains(id), !inEnglish.contains(id),
                names[id] == nil || best
            else { continue }
            guard let text = table.part(texts + offset, length) else { return nil }
            guard
                let name = shown(
                    platform == mac
                        ? String(String.UnicodeScalarView(text.data.map { Unicode.Scalar($0) }))
                        : String(decoding: text.uint16s, as: UTF16.self))
            else { continue }
            names[id] = name
            if best { inEnglish.insert(id) }
        }
        guard let family = names[Self.typographicFamily] ?? names[Self.family] else { return nil }
        guard let style = names[Self.typographicStyle] ?? names[Self.style], !plain.contains(style.lowercased()) else {
            return family
        }
        return "\(family) \(style)"
    }

    // The file is anyone's: no line breaks nor marks that turn the text around it, and no longer than a row
    private static func shown(_ name: String) -> String? {
        let kept = name.unicodeScalars.filter {
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        let text = String(String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces).prefix(longestName))
        return text.isEmpty ? nil : text
    }

    /// Some of the file, whose numbers are big-endian; nil for what is past its end
    private struct Bytes {
        let data: Data

        init(_ data: Data) { self.data = data }

        func uint16(_ at: Int) -> Int? {
            guard at >= 0, at <= data.count - 2 else { return nil }
            let start = data.startIndex + at
            return Int(data[start]) << 8 | Int(data[start + 1])
        }

        func uint32(_ at: Int) -> UInt32? {
            guard let high = uint16(at), let low = uint16(at + 2) else { return nil }
            return UInt32(high) << 16 | UInt32(low)
        }

        func part(_ offset: Int, _ length: Int) -> Bytes? {
            guard offset >= 0, length >= 0, offset <= data.count - length else { return nil }
            let start = data.startIndex + offset
            return Bytes(data[start..<(start + length)])
        }

        var uint16s: [UInt16] { stride(from: 0, to: data.count - 1, by: 2).compactMap { uint16($0).map(UInt16.init) } }
    }
}
