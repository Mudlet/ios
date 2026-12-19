import Foundation

// A trigger made from a line of the game's text: Android's ui/scripts/TriggerFromLine.kt. The pattern is tried here
// with ICU's regular expressions, which read what it is made of (\d+, \w+, \S+, .+, (?:...)?, ^, $ and escaped text)
// as Mudlet's PCRE does.

/// What a word of a line is in the pattern made from the line
public enum WordRole: CaseIterable, Sendable, Hashable {
    /// The pattern has the word as it is
    case fixed
    /// The pattern takes whatever is in the word's place, and hands it to the trigger's Lua
    case capture
    /// The pattern matches with the word there or not
    case optional

    /// The role a tap on the word gives it next: fixed, captured, optional, and fixed again
    public var next: WordRole {
        switch self {
        case .fixed: .capture
        case .capture: .optional
        case .optional: .fixed
        }
    }

    /// How word is written with this role, in a regex's own signs, which no language translates: (word), word?
    public func shows(_ word: String) -> String {
        switch self {
        case .fixed: word
        case .capture: "(\(word))"
        case .optional: "\(word)?"
        }
    }
}

/// text as a Perl regex that matches just it
public func regexLiteral(_ text: String) -> String {
    var out = ""
    for c in text {
        if #"\^$.|?*+()[]{}"#.contains(c) { out.append("\\") }
        out.append(c)
    }
    return out
}

/// A trigger's pattern being made from line, a line of the game's text: each of the line's words has a role (roles, in
/// the words' order), and what is between the words stays as it is. wholeLine has the pattern match only a line that
/// is all of this; wideCaptures lets a captured word's place hold several words.
///
/// The pattern is a substring, or an exact match for a whole line, while every word is fixed, and else a Perl regex.
public struct TriggerFromLine: Sendable, Hashable {
    /// The most of a line that names the trigger made from it
    public static let nameLength = 40

    public let line: String
    public var roles: [WordRole]
    public var wholeLine: Bool
    public var wideCaptures: Bool
    /// Where each word is in line, in UTF-16 units
    private let ranges: [NSRange]

    /// line with every word fixed
    public init(_ line: String) {
        let ranges = Self.wordRanges(line)
        self.init(line, roles: Array(repeating: .fixed, count: ranges.count), ranges: ranges)
    }

    /// nil when roles are not one for each of the line's words
    public init?(_ line: String, roles: [WordRole], wholeLine: Bool = false, wideCaptures: Bool = false) {
        let ranges = Self.wordRanges(line)
        guard ranges.count == roles.count else { return nil }
        self.init(line, roles: roles, ranges: ranges, wholeLine: wholeLine, wideCaptures: wideCaptures)
    }

    private init(_ line: String, roles: [WordRole], ranges: [NSRange], wholeLine: Bool = false, wideCaptures: Bool = false) {
        self.line = line
        self.roles = roles
        self.ranges = ranges
        self.wholeLine = wholeLine
        self.wideCaptures = wideCaptures
    }

    // Letters and digits, with the marks on them and the apostrophes and hyphens inside them: "goblin's" and
    // "well-known" are each one word, and so is a word of a script written with vowel signs, or an accent decomposed
    private static func wordRanges(_ line: String) -> [NSRange] {
        // Each part starts with a letter, digit or _: a mark alone, as an emoji's variation selector, is no word. The
        // zero-width non-joiner and joiner are within words, as Persian writes many
        let part = #"[\p{L}\p{N}_][\p{L}\p{M}\p{N}_\x{200C}\x{200D}]*"#
        let word = try? NSRegularExpression(pattern: "\(part)(?:['’-]\(part))*")
        return word?.matches(in: line, range: NSRange(location: 0, length: line.utf16.count)).map(\.range) ?? []
    }

    /// The line's words, which roles are of
    public var words: [String] { ranges.map { (line as NSString).substring(with: $0) } }

    /// With the word at index given its next role
    public func withNextRole(_ index: Int) -> TriggerFromLine {
        guard roles.indices.contains(index) else { return self }
        var next = self
        next.roles[index] = roles[index].next
        return next
    }

    /// Whether there is a pattern to make: a line of only optional words would match every line
    public var usable: Bool {
        !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (roles.isEmpty || roles.contains { $0 != .optional })
    }

    public var pattern: TriggerPattern {
        if roles.contains(where: { $0 != .fixed }) { return TriggerPattern(regex(), .regex) }
        if wholeLine { return TriggerPattern(line, .exact) }
        return TriggerPattern(line.trimmingCharacters(in: .whitespaces), .substring)
    }

    /// What the new trigger is called: the line, shortened
    public var name: String {
        String(line.trimmingCharacters(in: .whitespaces).prefix(Self.nameLength)).trimmingCharacters(in: .whitespaces)
    }

    private func regex() -> String {
        let text = line as NSString
        // What is before each word, and after the last: gaps[i] is before word i
        var gaps = (0...ranges.count).map { i -> String in
            let from = i == 0 ? 0 : NSMaxRange(ranges[i - 1])
            let to = i == ranges.count ? text.length : ranges[i].location
            return text.substring(with: NSRange(location: from, length: to - from))
        }
        if !wholeLine {
            gaps[0] = String(gaps[0].drop { $0.isWhitespace })
            gaps[gaps.count - 1] = String(gaps[gaps.count - 1].reversed().drop { $0.isWhitespace }.reversed())
        }
        let words = self.words
        // An optional word goes with the blanks before it, or, with nothing but optional words before it, with what is
        // after it
        let firstKept = roles.firstIndex { $0 != .optional } ?? roles.count
        var out = wholeLine ? "^" : ""
        for (i, word) in words.enumerated() {
            let gap = gaps[i]
            switch roles[i] {
            case .fixed:
                out += regexLiteral(gap) + regexLiteral(word)
            case .capture:
                out += regexLiteral(gap) + capture(word)
            case .optional where i > firstKept:
                let trimmed = String(gap.reversed().drop { $0.isWhitespace }.reversed())
                let blanks = String(gap.dropFirst(trimmed.count))
                out += regexLiteral(trimmed) + "(?:" + regexLiteral(blanks + word) + ")?"
            case .optional:
                // Through the blanks, with what is joined to the word before them: "Suddenly, " goes as one
                let after = gaps[i + 1]
                var taken = 0
                if let blank = after.firstIndex(where: \.isWhitespace) {
                    let rest = after[blank...]
                    taken = after.distance(from: after.startIndex, to: blank) + rest.prefix(while: \.isWhitespace).count
                }
                out += regexLiteral(gap) + "(?:" + regexLiteral(word + after.prefix(taken)) + ")?"
                gaps[i + 1] = String(after.dropFirst(taken))
            }
        }
        out += regexLiteral(gaps[gaps.count - 1])
        if wholeLine { out += "$" }
        return out
    }

    private func capture(_ word: String) -> String {
        if wideCaptures { return "(.+)" }
        // By scalar: a Character such as 1️⃣ sorts among the digits, though its marks are no digit to \d
        if word.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }) { return #"(\d+)"# }
        if word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) { return #"(\w+)"# }
        return #"(\S+)"#
    }

    /// What the pattern captures from text, in order, as the trigger's Lua has them from matches[2] on; empty where it
    /// captures nothing, and nil where text does not match
    public func captures(_ text: String) -> [String]? {
        let pattern = self.pattern
        switch pattern.type {
        case .exact:
            return text == pattern.text ? [] : nil
        case .regex:
            guard let regex = try? NSRegularExpression(pattern: pattern.text),
                let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count))
            else { return nil }
            return (1..<match.numberOfRanges).map { group in
                let range = match.range(at: group)
                return range.location == NSNotFound ? "" : (text as NSString).substring(with: range)
            }
        default:
            return text.contains(pattern.text) ? [] : nil
        }
    }

    /// How many of lines the pattern matches, as captures says of each: the screen counts the game's recent lines on
    /// each change, and compiling the pattern once for them all, not once a line, keeps a tap on a word quick
    public func matches(_ lines: [String]) -> Int {
        let pattern = self.pattern
        switch pattern.type {
        case .exact:
            return lines.count { $0 == pattern.text }
        case .regex:
            guard let regex = try? NSRegularExpression(pattern: pattern.text) else { return 0 }
            return lines.count { regex.firstMatch(in: $0, range: NSRange(location: 0, length: $0.utf16.count)) != nil }
        default:
            return lines.count { $0.contains(pattern.text) }
        }
    }
}
