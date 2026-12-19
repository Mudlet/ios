// Android's :suggest counts and classifies a string's UTF-16 units, as Kotlin's String and Char do, and its game
// lines' code points as Android's regular expressions (ICU's) do. These do the same over a string's utf16 view, so
// that what is learned, and the files players keep, are what they are on Android. A Swift string cannot hold a lone
// surrogate, so those cases of Android's never arise here.

typealias Units = [UInt16]

extension String {
    var units: Units { Array(utf16) }

    init(units: some Collection<UInt16>) {
        self = String(decoding: units, as: UTF16.self)
    }
}

enum TextUnits {
    /// The code point at i and how many units it takes, as Kotlin's codePointAt
    static func codePoint(_ u: Units, at i: Int) -> (cp: UInt32, count: Int) {
        let first = u[i]
        if UTF16.isLeadSurrogate(first), i + 1 < u.count, UTF16.isTrailSurrogate(u[i + 1]) {
            let cp = 0x10000 + ((UInt32(first) - 0xD800) << 10) + (UInt32(u[i + 1]) - 0xDC00)
            return (cp, 2)
        }
        return (UInt32(first), 1)
    }

    /// Where the run of code points from `from` that are all inRun ends
    static func codePointRunEnd(_ u: Units, from: Int, _ inRun: (UInt32) -> Bool) -> Int {
        var i = from
        while i < u.count {
            let (cp, count) = codePoint(u, at: i)
            if !inRun(cp) { break }
            i += count
        }
        return i
    }

    private static func category(_ cp: UInt32) -> Unicode.GeneralCategory? {
        Unicode.Scalar(cp)?.properties.generalCategory
    }

    private static func isLetterCategory(_ c: Unicode.GeneralCategory?) -> Bool {
        switch c {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    /// In `[\p{L}\p{N}_'-]`
    static func isWordCodePoint(_ cp: UInt32) -> Bool {
        if cp < 0x80 {
            return (0x61...0x7A).contains(cp) || (0x41...0x5A).contains(cp) || (0x30...0x39).contains(cp) || cp == 0x5F || cp == 0x27 || cp == 0x2D
        }
        let c = category(cp)
        return isLetterCategory(c) || c == .decimalNumber || c == .letterNumber || c == .otherNumber
    }

    /// ICU's `\s`: Unicode's White_Space
    static func isWhiteSpaceCodePoint(_ cp: UInt32) -> Bool {
        if cp == 0x20 || (0x09...0x0D).contains(cp) || cp == 0x85 { return true }
        guard cp >= 0x80 else { return false }
        let c = category(cp)
        return c == .spaceSeparator || c == .lineSeparator || c == .paragraphSeparator
    }

    /// ICU's `\d`: Unicode's Nd
    static func isDigitCodePoint(_ cp: UInt32) -> Bool {
        cp < 0x80 ? (0x30...0x39).contains(cp) : category(cp) == .decimalNumber
    }

    // Kotlin's Char predicates, which see a surrogate alone and so never call it a letter or a digit

    static func isLetter(_ unit: UInt16) -> Bool {
        !UTF16.isSurrogate(unit) && isLetterCategory(category(UInt32(unit)))
    }

    static func isDigit(_ unit: UInt16) -> Bool {
        !UTF16.isSurrogate(unit) && category(UInt32(unit)) == .decimalNumber
    }

    static func isLetterOrDigit(_ unit: UInt16) -> Bool {
        isLetter(unit) || isDigit(unit)
    }

    /// Lu, or Unicode's Other_Uppercase, as Java's Character.isUpperCase
    static func isUpperCase(_ unit: UInt16) -> Bool {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return false }
        return scalar.properties.isUppercase
    }

    /// Kotlin's Char.isWhitespace(): Java's isWhitespace or isSpaceChar
    static func isWhitespace(_ unit: UInt16) -> Bool {
        if (0x09...0x0D).contains(unit) || (0x1C...0x1F).contains(unit) { return true }
        let c = category(UInt32(unit))
        return c == .spaceSeparator || c == .lineSeparator || c == .paragraphSeparator
    }

    /// Kotlin's Char.lowercaseChar(): one unit's simple mapping, which is the first of its full one where that is
    /// longer (U+0130 to "i")
    static func lowercase(_ unit: UInt16) -> UInt16 {
        caseMapped(unit) { $0.lowercaseMapping }
    }

    /// Kotlin's Char.uppercaseChar(): one unit's simple mapping, which is the full one where that is one unit, else the
    /// unit itself (ß stays ß, where its full mapping is SS)
    static func uppercase(_ unit: UInt16) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return unit }
        let mapped = scalar.properties.uppercaseMapping.unicodeScalars
        guard mapped.count == 1, let only = mapped.first, only.value <= 0xFFFF else { return unit }
        return UInt16(only.value)
    }

    private static func caseMapped(_ unit: UInt16, _ mapping: (Unicode.Scalar.Properties) -> String) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)),
              let first = mapping(scalar.properties).unicodeScalars.first, first.value <= 0xFFFF
        else { return unit }
        return UInt16(first.value)
    }

    /// Kotlin's regionMatches with ignoreCase: equal units, or equal in upper or lower case
    static func sameIgnoringCase(_ a: UInt16, _ b: UInt16) -> Bool {
        a == b || uppercase(a) == uppercase(b) || lowercase(a) == lowercase(b)
    }

    static func hasPrefix(_ s: Units, _ prefix: Units, ignoreCase: Bool) -> Bool {
        guard prefix.count <= s.count else { return false }
        for i in prefix.indices where !(ignoreCase ? sameIgnoringCase(s[i], prefix[i]) : s[i] == prefix[i]) {
            return false
        }
        return true
    }

    static func equalIgnoringCase(_ a: Units, _ b: Units) -> Bool {
        a.count == b.count && hasPrefix(a, b, ignoreCase: true)
    }

    /// Kotlin's String.trim(), trimEnd() and isBlank()
    static func trim(_ s: Units) -> Units {
        var start = 0
        var end = s.count
        while start < end, isWhitespace(s[start]) { start += 1 }
        while end > start, isWhitespace(s[end - 1]) { end -= 1 }
        return Array(s[start..<end])
    }

    static func trimEnd(_ s: Units) -> Units {
        var end = s.count
        while end > 0, isWhitespace(s[end - 1]) { end -= 1 }
        return Array(s[0..<end])
    }

    static func isBlank(_ s: Units) -> Bool {
        s.allSatisfy(isWhitespace)
    }

    /// Kotlin's String.compareTo: by UTF-16 unit
    static func precedes(_ a: String, _ b: String) -> Bool {
        a.utf16.lexicographicallyPrecedes(b.utf16)
    }
}

extension String {
    /// Lower case as Android's keys are made, by Kotlin's lowercase(): Swift's lowercased() maps each character alone,
    /// and so misses a capital sigma that ends a word becoming ς. Android's String.toLowerCase (libcore's CaseMapper)
    /// decides that by the characters either side of it alone, unless the text holds İ or a character outside the
    /// Basic Multilingual Plane, which it leaves to ICU, whose Final_Sigma skips the case-ignorable between
    var lowercasedAsJava: String {
        let scalars = Array(unicodeScalars)
        guard scalars.contains("\u{03A3}") else { return lowercased() }
        let byICU = scalars.contains { $0 == "\u{0130}" || $0.value > 0xFFFF }
        var out = String.UnicodeScalarView()
        for (i, scalar) in scalars.enumerated() {
            let final = byICU ? Self.endsAWordAsICU(scalars, at: i) : Self.endsAWordAsCaseMapper(scalars, at: i)
            if scalar == "\u{03A3}" && final {
                out.append("\u{03C2}")
            } else {
                out.append(contentsOf: String(scalar).lowercased().unicodeScalars)
            }
        }
        return String(out)
    }

    /// Android's Character.isLowerCase, isUpperCase or isTitleCase, which are ICU's u_islower, u_isupper and u_istitle:
    /// the general categories alone, not Unicode's Lowercase and Uppercase, which take in more (U+0345, ª, ʰ)
    private static func isCasedAsJava(_ scalar: Unicode.Scalar) -> Bool {
        [.lowercaseLetter, .uppercaseLetter, .titlecaseLetter].contains(scalar.properties.generalCategory)
    }

    /// CaseMapper.isFinalSigma: a cased character just before, and none just after
    private static func endsAWordAsCaseMapper(_ scalars: [Unicode.Scalar], at i: Int) -> Bool {
        i > 0 && isCasedAsJava(scalars[i - 1]) && (i + 1 == scalars.count || !isCasedAsJava(scalars[i + 1]))
    }

    /// Unicode's Final_Sigma, as ICU: a cased letter before, and none after, skipping the case-ignorable between
    private static func endsAWordAsICU(_ scalars: [Unicode.Scalar], at i: Int) -> Bool {
        func casedFirst(_ indices: some Sequence<Int>) -> Bool {
            for j in indices where !scalars[j].properties.isCaseIgnorable {
                return scalars[j].properties.isCased
            }
            return false
        }
        return casedFirst((0..<i).reversed()) && !casedFirst((i + 1)..<scalars.count)
    }
}
