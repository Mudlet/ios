/// Keeps a game line and a script's speech of the same words from both being read by the screen reader, as when a
/// package speaks each line with `ttsSpeak()` while "Read new text aloud" is on (docs/architecture.md, "Game notices
/// and packages"). Words are the same once case, punctuation and spacing are set aside, and an echo is one within
/// windowMs. Each record answers one echo: the game sending the same line twice is still read twice.
public struct SpeechEchoes: Sendable, Hashable {
    private struct Heard: Sendable, Hashable {
        let words: String
        let atMs: Int
    }

    public static let windowMs = 1_000

    // A flood of lines within the window keeps only the latest
    private static let maxKept = 32

    public let windowMs: Int
    private var lines: [Heard] = []
    private var speech: [Heard] = []

    public init(windowMs: Int = SpeechEchoes.windowMs) {
        self.windowMs = windowMs
    }

    /// A game line the screen reader was given at nowMs
    public mutating func lineRead(_ text: String, nowMs: Int) { Self.remember(&lines, text, nowMs, windowMs) }

    /// A script's speech the screen reader was given at nowMs
    public mutating func speechSaid(_ text: String, nowMs: Int) { Self.remember(&speech, text, nowMs, windowMs) }

    /// Whether the game line text repeats a script's speech said within the window, which it then uses up
    public mutating func lineEchoesSpeech(_ text: String, nowMs: Int) -> Bool { Self.take(&speech, text, nowMs, windowMs) }

    /// Whether the script's speech text repeats a game line read within the window, which it then uses up
    public mutating func speechEchoesLine(_ text: String, nowMs: Int) -> Bool { Self.take(&lines, text, nowMs, windowMs) }

    private static func remember(_ heard: inout [Heard], _ text: String, _ nowMs: Int, _ windowMs: Int) {
        forget(&heard, nowMs, windowMs)
        let words = words(text)
        if words.isEmpty { return }
        if heard.count == maxKept { heard.removeFirst() }
        heard.append(Heard(words: words, atMs: nowMs))
    }

    private static func take(_ heard: inout [Heard], _ text: String, _ nowMs: Int, _ windowMs: Int) -> Bool {
        forget(&heard, nowMs, windowMs)
        let words = words(text)
        guard let i = heard.firstIndex(where: { $0.words == words }) else { return false }
        heard.remove(at: i)
        return true
    }

    private static func forget(_ heard: inout [Heard], _ nowMs: Int, _ windowMs: Int) {
        while let first = heard.first, nowMs - first.atMs > windowMs { heard.removeFirst() }
    }

    /// The index of the first of lines with the same words as text, or -1
    public static func indexOfSame(_ lines: [String], _ text: String) -> Int {
        let words = words(text)
        return words.isEmpty ? -1 : lines.firstIndex { Self.words($0) == words } ?? -1
    }

    /// text's runs of letters and digits in lower case, one space apart: empty for one with none
    public static func words(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var space = false
        for c in text.unicodeScalars {
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber:
                if space && !out.isEmpty { out.append(" ") }
                space = false
                // Java's Character.toLowerCase(int) maps one code point to one; the full mapping differs from it only
                // for U+0130, whose first code point is the simple mapping's
                out.append(c.properties.lowercaseMapping.unicodeScalars.first ?? c)
            default:
                space = true
            }
        }
        return String(out)
    }
}
