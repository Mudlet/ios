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

    /// Kotlin's Char.uppercaseChar(), Java's simple mapping, as far as sameIgnoringCase can tell: where the full mapping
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

    /// Kotlin's Char.equals with ignoreCase
    static func sameIgnoringCase(_ a: UInt16, _ b: UInt16) -> Bool {
        if a == b { return true }
        let upperA = uppercase(a)
        let upperB = uppercase(b)
        return upperA == upperB || lowercase(upperA) == lowercase(upperB)
    }

    /// Kotlin's String.indexOf(other, startIndex, ignoreCase = true) over UTF-16 units; -1 where there is none
    static func indexIgnoringCase(_ text: [UInt16], of query: [UInt16], from startIndex: Int) -> Int {
        let start = max(startIndex, 0)
        guard start + query.count <= text.count else { return -1 }
        outer: for index in start...(text.count - query.count) {
            for i in query.indices where !sameIgnoringCase(text[index + i], query[i]) { continue outer }
            return index
        }
        return -1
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
