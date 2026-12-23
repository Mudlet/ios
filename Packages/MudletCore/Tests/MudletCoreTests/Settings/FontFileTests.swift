import Foundation
import MudletCore
import Testing

/// The fonts the app carries, read from the repository
enum CarriedFonts {
    static func data(_ name: String) throws -> Data {
        let root = (0..<6).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        return try Data(contentsOf: root.appendingPathComponent("App/Resources/Fonts/\(name).ttf"))
    }
}

// What a font file says of itself, read from the fonts the app carries and from damaged copies of them
@Suite struct FontFileTests {
    private let vera: Data

    init() throws {
        vera = try CarriedFonts.data("VeraMono")
    }

    @Test func aFontIsCalledItsFamilyAndAnyStyleOfItsOwn() throws {
        #expect(try FontFile(CarriedFonts.data("UbuntuMono-R"))?.name == "Ubuntu Mono")
        // Whose plain style is "Roman"
        #expect(FontFile(vera)?.name == "Bitstream Vera Sans Mono")
        #expect(try FontFile(CarriedFonts.data("UbuntuMono-BI"))?.name == "Ubuntu Mono Bold Italic")
        #expect(try FontFile(CarriedFonts.data("VeraMoBd"))?.name == "Bitstream Vera Sans Mono Bold")
    }

    @Test func aFontCutShortAnywhereIsNone() {
        let end = records.map { Int(uint32(vera, $0 + 8) + uint32(vera, $0 + 12)) }.max() ?? 0
        #expect(end > 200)
        // Without the padding after its last table
        #expect(FontFile(vera.prefix(end)) != nil)
        for length in Array(stride(from: 0, to: end, by: 97)) + Array((end - 200)..<end) {
            #expect(FontFile(vera.prefix(length)) == nil, "the first \(length) bytes")
        }
    }

    @Test func aFontWithoutATableThatDrawingNeedsIsNone() throws {
        for table in ["cmap", "head", "hhea", "hmtx", "maxp", "glyf", "loca"] {
            #expect(FontFile(try with(table, called: "none")) == nil, "no \(table)")
        }
        // A table drawing does without
        #expect(FontFile(try with("prep", called: "none")) != nil)
    }

    @Test func aFontWithoutANameIsStillAFont() throws {
        let font = FontFile(try with("name", called: "none"))
        #expect(font != nil)
        #expect(font?.name == nil)
        // Nor does a list of names that points past its end make it none: the number of them, made the most
        let table = Int(uint32(vera, try record(of: "name") + 8))
        var endless = vera
        endless.replaceSubrange((table + 2)..<(table + 4), with: [0xFF, 0xFF])
        #expect(FontFile(endless) != nil)
        // Nor one whose head table gives letters no size a sound one
        var sizeless = vera
        let head = Int(uint32(vera, try record(of: "head") + 8))
        sizeless.replaceSubrange((head + 18)..<(head + 20), with: [0, 0])
        #expect(FontFile(sizeless) == nil)
    }

    @Test func aNameLosesWhatCouldTurnOrBreakTheTextAroundIt() {
        // The family in UTF-16 as Windows has it, its B and i now a line break and a mark that turns text to the left
        let family = utf16("Bitstream Vera Sans Mono")
        let turned = utf16("\n\u{202E}tstream Vera Sans Mono")
        var font = vera
        var found = 0
        while let range = font.range(of: family) {
            font.replaceSubrange(range, with: turned)
            found += 1
        }
        #expect(found > 0)
        #expect(FontFile(font)?.name == "tstream Vera Sans Mono")
    }

    // Where Vera's list of tables has each
    private var records: [Int] {
        let count = Int(uint32(vera, 4) >> 16)
        return (0..<count).map { 12 + 16 * $0 }
    }

    private func record(of table: String) throws -> Int {
        try #require(records.first { vera[$0..<($0 + 4)].elementsEqual(table.utf8) })
    }

    private func with(_ table: String, called name: String) throws -> Data {
        let at = try record(of: table)
        var font = vera
        font.replaceSubrange(at..<(at + 4), with: Data(name.utf8))
        return font
    }

    private func uint32(_ data: Data, _ at: Int) -> UInt32 { data[at..<(at + 4)].reduce(0) { $0 << 8 | UInt32($1) } }

    private func utf16(_ text: String) -> Data { Data(text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }) }
}
