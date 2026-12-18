// Android reads style sheets and rich text as Kotlin's String and Char do: by UTF-16 unit, with Java's predicates,
// number parsing and rounding. These do the same over a string's utf16 view, so that a sheet or a label's text reads
// here as it reads there. A Swift string cannot hold a lone surrogate, so one made of an escape or a character
// reference is U+FFFD where it becomes a String.

typealias Units = [UInt16]

extension String {
    init(units: some Collection<UInt16>) {
        self = String(decoding: units, as: UTF16.self)
    }
}

/// The UTF-16 unit of an ASCII character
@inline(__always)
func u(_ s: Unicode.Scalar) -> UInt16 {
    UInt16(s.value)
}

enum LabelText {
    static func units(_ s: String) -> Units {
        Array(s.utf16)
    }

    static func isAsciiDigit(_ c: UInt16) -> Bool {
        c >= 0x30 && c <= 0x39
    }

    /// Kotlin's Char.isWhitespace(): Java's isWhitespace or isSpaceChar
    static func isWhitespace(_ unit: UInt16) -> Bool {
        if (0x09...0x0D).contains(unit) || (0x1C...0x1F).contains(unit) || unit == 0x20 { return true }
        if unit < 0x80 || UTF16.isSurrogate(unit) { return false }
        switch Unicode.Scalar(UInt32(unit))?.properties.generalCategory {
        case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
        default: return false
        }
    }

    /// Kotlin's Char.isLetter(), which sees a surrogate alone and so never calls it a letter
    static func isLetter(_ unit: UInt16) -> Bool {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    /// Kotlin's Char.isDigit(): Unicode's Nd
    static func isDigit(_ unit: UInt16) -> Bool {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return false }
        return scalar.properties.generalCategory == .decimalNumber
    }

    static func lowercase(_ unit: UInt16) -> UInt16 {
        caseMapped(unit) { $0.lowercaseMapping }
    }

    // A capital is the full mapping where that is one unit, else the unit itself: ß stays ß, where its full mapping is SS
    static func uppercase(_ unit: UInt16) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)) else { return unit }
        let mapped = scalar.properties.uppercaseMapping.unicodeScalars
        guard mapped.count == 1, let only = mapped.first, only.value <= 0xFFFF else { return unit }
        return UInt16(only.value)
    }

    // One unit's simple mapping, the first of its full one where that is longer, as Kotlin's Char has it
    private static func caseMapped(_ unit: UInt16, _ mapping: (Unicode.Scalar.Properties) -> String) -> UInt16 {
        guard !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)),
              let first = mapping(scalar.properties).unicodeScalars.first, first.value <= 0xFFFF
        else { return unit }
        return UInt16(first.value)
    }

    /// Kotlin's and Java's equality of two characters ignoring case
    static func sameIgnoringCase(_ a: UInt16, _ b: UInt16) -> Bool {
        if a == b { return true }
        let ua = uppercase(a)
        let ub = uppercase(b)
        return ua == ub || lowercase(ua) == lowercase(ub)
    }

    /// Kotlin's String.lowercase(), Java's toLowerCase(Locale.ROOT)
    static func lowercase(_ s: Units) -> Units {
        if s.allSatisfy({ $0 < 0x80 }) {
            return s.map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }
        }
        return Array(String(units: s).lowercased().utf16)
    }

    static func startsWith(_ s: Units, _ prefix: Units, at: Int = 0, ignoreCase: Bool = false) -> Bool {
        guard at >= 0, at + prefix.count <= s.count else { return false }
        for k in prefix.indices {
            let a = s[at + k]
            let b = prefix[k]
            if ignoreCase ? !sameIgnoringCase(a, b) : a != b { return false }
        }
        return true
    }

    static func startsWith(_ s: Units, _ prefix: String, at: Int = 0, ignoreCase: Bool = false) -> Bool {
        let count = prefix.utf16.count
        guard at >= 0, at + count <= s.count else { return false }
        var i = at
        for b in prefix.utf16 {
            let a = s[i]
            if ignoreCase ? !sameIgnoringCase(a, b) : a != b { return false }
            i += 1
        }
        return true
    }

    static func endsWith(_ s: Units, _ suffix: String, ignoreCase: Bool = false) -> Bool {
        startsWith(s, suffix, at: s.count - suffix.utf16.count, ignoreCase: ignoreCase)
    }

    static func equals(_ a: Units, _ b: String, ignoreCase: Bool) -> Bool {
        let b = units(b)
        return a.count == b.count && startsWith(a, b, ignoreCase: ignoreCase)
    }

    static func indexOf(_ s: Units, _ c: UInt16, from: Int = 0) -> Int {
        var i = max(from, 0)
        while i < s.count {
            if s[i] == c { return i }
            i += 1
        }
        return -1
    }

    static func indexOf(_ s: Units, _ needle: String, from: Int = 0) -> Int {
        let needle = units(needle)
        var i = max(from, 0)
        while i + needle.count <= s.count {
            if startsWith(s, needle, at: i) { return i }
            i += 1
        }
        return -1
    }

    static func contains(_ s: Units, _ needle: String) -> Bool {
        indexOf(s, needle) >= 0
    }

    static func trim(_ s: Units, _ drop: (UInt16) -> Bool = isWhitespace) -> Units {
        var start = 0
        var end = s.count
        while start < end, drop(s[start]) { start += 1 }
        while end > start, drop(s[end - 1]) { end -= 1 }
        return Array(s[start..<end])
    }

    static func trimStart(_ s: Units, _ drop: (UInt16) -> Bool) -> Units {
        var start = 0
        while start < s.count, drop(s[start]) { start += 1 }
        return Array(s[start...])
    }

    static func trimEnd(_ s: Units, _ drop: (UInt16) -> Bool) -> Units {
        var end = s.count
        while end > 0, drop(s[end - 1]) { end -= 1 }
        return Array(s[..<end])
    }

    /// Kotlin's split at one character: every part, the empty ones too
    static func split(_ s: Units, _ separators: Set<UInt16>) -> [Units] {
        var parts: [Units] = []
        var start = 0
        for (i, c) in s.enumerated() where separators.contains(c) {
            parts.append(Array(s[start..<i]))
            start = i + 1
        }
        parts.append(Array(s[start...]))
        return parts
    }

    static func split(_ s: Units, _ separator: UInt16) -> [Units] {
        split(s, [separator])
    }

    static func removePrefix(_ s: Units, _ prefix: String) -> Units {
        startsWith(s, prefix) ? Array(s[units(prefix).count...]) : s
    }

    static func removeSuffix(_ s: Units, _ suffix: String) -> Units {
        endsWith(s, suffix) ? Array(s[..<(s.count - units(suffix).count)]) : s
    }

    /// Kotlin's removeSurrounding(delimiter)
    static func removeSurrounding(_ s: Units, _ delimiter: String) -> Units {
        let d = units(delimiter)
        guard s.count >= 2 * d.count, startsWith(s, d), endsWith(s, delimiter) else { return s }
        return Array(s[d.count..<(s.count - d.count)])
    }

    /// Java's Character.digit() of one unit: an ASCII or full-width Latin letter from 10, or a decimal digit of any
    /// script; -1 for none below radix
    static func digit(_ unit: UInt16, radix: Int) -> Int {
        var value = -1
        switch unit {
        case 0x30...0x39: value = Int(unit) - 0x30
        case 0x41...0x5A: value = Int(unit) - 0x41 + 10
        case 0x61...0x7A: value = Int(unit) - 0x61 + 10
        case 0xFF21...0xFF3A: value = Int(unit) - 0xFF21 + 10
        case 0xFF41...0xFF5A: value = Int(unit) - 0xFF41 + 10
        default:
            if !UTF16.isSurrogate(unit), let scalar = Unicode.Scalar(UInt32(unit)),
               scalar.properties.numericType == .decimal, let n = scalar.properties.numericValue {
                value = Int(n)
            }
        }
        return value < radix ? value : -1
    }

    /// Kotlin's String.toIntOrNull(radix) or toLongOrNull(radix): a sign, then digits as Java's Character.digit()
    /// reads them; nil past bits' range
    static func toInt(_ s: Units, radix: Int = 10, bits: Int = 32) -> Int? {
        guard let first = s.first else { return nil }
        var start = 0
        var negative = false
        if first < u("0") {
            if s.count == 1 { return nil }
            start = 1
            if first == u("-") {
                negative = true
            } else if first != u("+") {
                return nil
            }
        }
        // Long's least value is left out, as no caller reads a negative Long
        let limit = bits == 64 ? Int64.max : Int64(Int32.max) + (negative ? 1 : 0)
        var n: Int64 = 0
        for i in start..<s.count {
            let d = digit(s[i], radix: radix)
            if d < 0 { return nil }
            let (times, overflow) = n.multipliedReportingOverflow(by: Int64(radix))
            let (sum, carry) = times.addingReportingOverflow(Int64(d))
            if overflow || carry || sum > limit { return nil }
            n = sum
        }
        return Int(negative ? -n : n)
    }

    /// Kotlin's Double.toInt() and Float.toInt(): toward 0, NaN as 0, and Int's ends past them
    static func toInt32(_ x: Double) -> Int {
        if x.isNaN { return 0 }
        if x >= Double(Int32.max) { return Int(Int32.max) }
        if x <= Double(Int32.min) { return Int(Int32.min) }
        return Int(x)
    }

    /// Java's Math.round(): the nearest whole number, a half up, toward positive infinity
    static func round(_ x: Double) -> Int {
        let f = x.rounded(.down)
        return toInt32(x - f >= 0.5 ? f + 1 : f)
    }

    static func round(_ x: Float) -> Int {
        round(Double(x))
    }

    /// Kotlin's String.toDoubleOrNull(): Java's floating-point literal, with NaN, Infinity, a hex significand and a
    /// suffix f, F, d or D, between characters up to U+0020
    static func toDouble(_ s: Units) -> Double? {
        javaNumber(s).flatMap { $0.isNaN ? .nan : $0.infinite != 0 ? Double($0.infinite) * .infinity : Double($0.text) }
    }

    /// Kotlin's String.toFloatOrNull(), rounded once to a Float as Java rounds it
    static func toFloat(_ s: Units) -> Float? {
        javaNumber(s).flatMap { $0.isNaN ? .nan : $0.infinite != 0 ? Float($0.infinite) * .infinity : Float($0.text) }
    }

    private struct JavaNumber {
        var text = ""
        var isNaN = false
        var infinite = 0
    }

    private static func javaNumber(_ s: Units) -> JavaNumber? {
        var start = 0
        var end = s.count
        while start < end, s[start] <= 0x20 { start += 1 }
        while end > start, s[end - 1] <= 0x20 { end -= 1 }
        var i = start
        var sign = ""
        if i < end, s[i] == u("+") || s[i] == u("-") {
            sign = s[i] == u("-") ? "-" : ""
            i += 1
        }
        let rest = Array(s[i..<end])
        if rest == units("NaN") { return JavaNumber(isNaN: true) }
        if rest == units("Infinity") { return JavaNumber(infinite: sign == "-" ? -1 : 1) }
        var body = rest
        if let last = body.last, [u("f"), u("F"), u("d"), u("D")].contains(last) { body.removeLast() }
        func run(_ at: Int, _ isDigit: (UInt16) -> Bool) -> Int {
            var j = at
            while j < body.count, isDigit(body[j]) { j += 1 }
            return j
        }
        let isHex: (UInt16) -> Bool = { $0 < 0x80 && digit($0, radix: 16) >= 0 }
        if body.count >= 2, body[0] == u("0"), body[1] == u("x") || body[1] == u("X") {
            var j = run(2, isHex)
            let whole = j > 2
            var fraction = false
            if j < body.count, body[j] == u(".") {
                let k = run(j + 1, isHex)
                fraction = k > j + 1
                j = k
            }
            guard whole || fraction, j < body.count, body[j] == u("p") || body[j] == u("P") else { return nil }
            j += 1
            if j < body.count, body[j] == u("+") || body[j] == u("-") { j += 1 }
            let k = run(j, isAsciiDigit)
            guard k > j, k == body.count else { return nil }
            return JavaNumber(text: sign + String(units: body))
        }
        var j = run(0, isAsciiDigit)
        let whole = j > 0
        var fraction = false
        if j < body.count, body[j] == u(".") {
            let k = run(j + 1, isAsciiDigit)
            fraction = k > j + 1
            j = k
        }
        guard whole || fraction else { return nil }
        if j < body.count, body[j] == u("e") || body[j] == u("E") {
            j += 1
            if j < body.count, body[j] == u("+") || body[j] == u("-") { j += 1 }
            let k = run(j, isAsciiDigit)
            guard k > j else { return nil }
            j = k
        }
        guard j == body.count else { return nil }
        // Leading zeros, which Java reads as nothing, are left out: a long enough run of them makes the Float and
        // Double of some Swift toolchains give nil
        var zeros = 0
        while zeros + 1 < body.count, body[zeros] == u("0"), isAsciiDigit(body[zeros + 1]) { zeros += 1 }
        return JavaNumber(text: sign + String(units: body[zeros...]))
    }
}
