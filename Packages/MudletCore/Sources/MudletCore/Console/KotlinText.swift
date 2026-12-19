// Android's console code measures and compares a line's text by its UTF-16 units, as Kotlin's String and Char do,
// and so do these, over a string's utf16 view, so that a search finds and a copy cuts where Android's do.

enum KotlinText {
    /// Kotlin's Char.isWhitespace(): Java's isWhitespace or isSpaceChar
    static func isWhitespace(_ unit: UInt16) -> Bool {
        if (0x09...0x0D).contains(unit) || (0x1C...0x1F).contains(unit) { return true }
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return false }
        let c = scalar.properties.generalCategory
        return c == .spaceSeparator || c == .lineSeparator || c == .paragraphSeparator
    }

    /// Kotlin's Char.uppercaseChar(), Java's simple mapping, as far as folded can tell: where the full mapping
    /// is longer, the character itself (U+00DF stays, not "S"). The simple capital of a few of those, U+1FB3's U+1FBC,
    /// lowercases back to them, so keeping them matches the same characters.
    static func uppercase(_ unit: UInt16) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return unit }
        return single(scalar.properties.uppercaseMapping) ?? unit
    }

    /// Kotlin's Char.lowercaseChar(): the simple mapping, the first of the full one where that is longer (U+0130 to "i")
    static func lowercase(_ unit: UInt16) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)),
              let first = scalar.properties.lowercaseMapping.unicodeScalars.first, first.value <= 0xFFFF
        else { return unit }
        return UInt16(first.value)
    }

    private static func single(_ mapping: String) -> UInt16? {
        let scalars = mapping.unicodeScalars
        guard scalars.count == 1, let only = scalars.first, only.value <= 0xFFFF else { return nil }
        return UInt16(only.value)
    }

    // Each unit as folded gives it, worked out once: a search folds every unit of the scrollback, and Unicode's
    // mappings make a String each time they are asked for one
    private static let folds: [UInt16] = (0...0xFFFF).map { lowercase(uppercase(UInt16($0))) }

    /// What Kotlin's Char.equals with ignoreCase compares a unit by: two units are the same, their uppercases are, or
    /// those uppercases' lowercases are, each of which makes the last true
    static func folded(_ unit: UInt16) -> UInt16 { folds[Int(unit)] }

    /// Each of units folded
    static func folded(_ units: some Sequence<UInt16>) -> [UInt16] {
        folds.withUnsafeBufferPointer { folds in units.map { folds[Int($0)] } }
    }

    /// Kotlin's String.indexOf(other, startIndex, ignoreCase = true) over UTF-16 units, of text and query folded; -1
    /// where there is none
    static func index(_ text: [UInt16], of query: [UInt16], from startIndex: Int) -> Int {
        let start = max(startIndex, 0)
        guard start + query.count <= text.count else { return -1 }
        return text.withUnsafeBufferPointer { text in
            query.withUnsafeBufferPointer { query in
                outer: for index in start...(text.count - query.count) {
                    for i in 0..<query.count where text[index + i] != query[i] { continue outer }
                    return index
                }
                return -1
            }
        }
    }

    /// Kotlin's String.trim()
    static func trim(_ text: String) -> String {
        let units = Array(text.utf16)
        var start = 0
        var end = units.count
        while start < end && isWhitespace(units[start]) { start += 1 }
        while end > start && isWhitespace(units[end - 1]) { end -= 1 }
        return String(decoding: units[start..<end], as: UTF16.self)
    }
}
