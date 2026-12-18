/// Whether a suggestion is a whole command or completes the word at the cursor
public enum SuggestionKind: Sendable, Hashable { case command, word }

/// Where a suggestion came from; the best-scoring source wins when two give the same text
public enum SuggestionSource: Sendable, Hashable {
    /// A command the player sent before, matched against the input
    case history
    /// What the player usually sends after their previous command
    case sequence
    /// What the player sent before after a game line like the latest ones
    case line
    /// A word from recent game output, completing the word at the cursor
    case output
}

/// One candidate for the input line. text is the whole input line it leads to, with the cursor at cursor, in UTF-16
/// units; label is what to show (the command, or the completed word).
public struct Suggestion: Sendable, Hashable {
    public var text: String
    public var cursor: Int
    public var label: String
    public var kind: SuggestionKind
    public var source: SuggestionSource
    public var score: Double

    public init(text: String, cursor: Int, label: String, kind: SuggestionKind, source: SuggestionSource, score: Double) {
        self.text = text
        self.cursor = cursor
        self.label = label
        self.kind = kind
        self.source = source
        self.score = score
    }
}

/// The ranked, de-duplicated candidates for an input, best first. ghost is set when the best one only adds text after
/// the cursor at the end of the input, so the UI can show that text greyed after the cursor (fish style) and accept it
/// with one key: it is the text to append.
public struct Suggestions: Sendable, Hashable {
    public var input: String
    public var items: [Suggestion]
    public var ghost: String?

    public init(input: String, items: [Suggestion], ghost: String?) {
        self.input = input
        self.items = items
        self.ghost = ghost
    }

    static func of(_ input: String, cursor: Int, items: [Suggestion]) -> Suggestions {
        let typed = input.units
        var ghost: String?
        if let top = items.first?.text.units, cursor == typed.count, !TextUnits.isBlank(typed), top.count > typed.count,
           TextUnits.hasPrefix(top, typed, ignoreCase: false) {
            ghost = String(units: top[typed.count...])
        }
        return Suggestions(input: input, items: items, ghost: ghost)
    }
}
