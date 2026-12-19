import Foundation
import Testing
@testable import MudletSuggest

/// Learning from a game line splits and keys it exactly as ICU's regular expressions do, which Android's are
struct ObserveLineTests {
    private static let word = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}_'-]+")
    private static let spaces = try! NSRegularExpression(pattern: "\\s+")
    private static let digits = try! NSRegularExpression(pattern: "\\d+")

    @Test func everyCodePointIsSplitAndKeyedAsByICU() {
        var differ: [String] = []
        // All of the first 0x3000 code points and every 11th after: ICU's regular expressions take a while, and the
        // classes come in blocks
        let points = Array(0..<0x3000) + Array(stride(from: 0x3000, through: 0x10FFFF, by: 11))
        for cp in points {
            // Swift's own Unicode data can be newer than the ICU Foundation has: a character only one of them knows
            // is told apart by that, not by the code here
            guard let scalar = Unicode.Scalar(UInt32(cp)), scalar.properties.age.map({ ($0.major, $0.minor) <= (15, 0) }) ?? true else { continue }
            // Apple's ICU gives some of Apple's private use characters properties of their own; Android's, and Swift's
            // data, leave them private use
            if scalar.properties.generalCategory == .privateUse { continue }
            let c = String(scalar)
            for line in ["Ab\(c)12\(c)Cd x\(c)y 3\(c) the \(c)Ann\(c)'-x\(c) 7\(c)7 end", "\(c)\(c)\(c) ab\(c)"] where !sameAsRegex(line) {
                differ.append(String(format: "U+%04X", cp))
            }
        }
        #expect(differ.isEmpty, "\(differ.prefix(20))")
    }

    @Test func randomLinesAreSplitAndKeyedAsByICU() {
        var rng = SeededRandom(seed: 9011)
        for _ in 0..<20_000 {
            var line = ""
            for _ in 0..<Int.random(in: 0..<100, using: &rng) { line += Self.tricky.randomElement(using: &rng)! }
            #expect(sameAsRegex(line), "\(line.unicodeScalars.map { String(format: "%04X", $0.value) })")
        }
    }

    private func sameAsRegex(_ line: String) -> Bool {
        var words: [String] = []
        forEachOutputWord(line) { words.append($0) }
        return words == regexWords(line) && CommandSuggester.normalizeLine(line) == regexNormalizeLine(line)
    }

    private func matches(_ regex: NSRegularExpression, _ text: String) -> [String] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    private func regexWords(_ line: String) -> [String] {
        matches(Self.word, line)
            .map { String(units: Kotlin.trim($0.units) { $0 == 0x27 || $0 == 0x2D }) }
            .filter { $0.utf16.count >= 3 && !$0.utf16.allSatisfy(TextUnits.isDigit) }
    }

    private func regexNormalizeLine(_ line: String) -> String? {
        let trimmed = String(units: TextUnits.trim(line.units))
        let ns = trimmed as NSString
        var words: [String] = []
        var from = 0
        let gaps = Self.spaces.matches(in: trimmed, range: NSRange(location: 0, length: ns.length)).map(\.range)
        for gap in gaps + [NSRange(location: ns.length, length: 0)] {
            if gap.location > from { words.append(ns.substring(with: NSRange(location: from, length: gap.location - from))) }
            from = gap.location + gap.length
        }
        words = Array(words.prefix(16))
        let key = words.enumerated().map { i, word -> String in
            let u = word.units
            if i > 0 && TextUnits.isUpperCase(u[0]) {
                return "*" + String(units: u.drop(while: TextUnits.isLetter))
            }
            // Kotlin's lowercase(), whose final sigma greekKeysEndInAFinalSigmaAsJavasLowerCaseDoes holds to its values
            let lower = word.lowercasedAsJava
            return Self.digits.stringByReplacingMatches(in: lower, range: NSRange(location: 0, length: (lower as NSString).length), withTemplate: "#")
        }.joined(separator: " ")
        return key.utf16.filter(TextUnits.isLetter).count >= 3 ? key : nil
    }

    // Android's list, but for its lone surrogates, which a Swift string cannot hold
    private static let tricky = [
        "a", "Z", "é", "Ä", "ß", "İ", "ı", "Σ", "ς", "ΟΔΟΣ", "ǅ", "ʰ", "中", "ー", "_", "'", "-", "--", "''",
        " ", "  ", "\t", "\n", "\u{0b}", "\u{0c}", "\r", "\u{1c}", "\u{85}", "\u{a0}", "\u{2007}", "\u{202f}",
        "\u{2028}", "\u{2029}", "\u{1680}", "\u{3000}", "\u{200b}", "", "0", "7", "42", "٣", "۹", "१", "²", "½", "Ⅻ",
        "𝟎", "𝐀", "𐐀", "😀", ".", ",", "<", ">", "!",
        "Ann", "bob", "HP", "x2", "3rd", "o'clock", "-ish", "well-known",
    ]
}

private enum Kotlin {
    static func trim(_ u: Units, _ drop: (UInt16) -> Bool) -> Units {
        var start = 0
        var end = u.count
        while start < end && drop(u[start]) { start += 1 }
        while end > start && drop(u[end - 1]) { end -= 1 }
        return Array(u[start..<end])
    }
}

/// SplitMix64, so the random lines are the same each run
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
