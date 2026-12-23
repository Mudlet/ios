/// The search of the main console's scrollback, as desktop's search box does it
public enum ScrollbackSearch {
    /// Where query starts in text, in UTF-16 units, as desktop's buffer search finds it
    /// (`TConsole::slot_searchBufferUp`): each match from the character after the last one's start, so matches may
    /// overlap, and with case ignored.
    public static func matchStarts(_ text: String, query: String) -> [Int] {
        if query.isEmpty { return [] }
        let units = KotlinText.folded(text.utf16)
        let wanted = KotlinText.folded(query.utf16)
        var starts: [Int] = []
        var at = KotlinText.index(units, of: wanted, from: 0)
        while at >= 0 {
            starts.append(at)
            at = KotlinText.index(units, of: wanted, from: at + 1)
        }
        return starts
    }

    /// The stretches of text that query matches, in UTF-16 units, matches that overlap or touch as one. A match that
    /// starts or ends inside a character, as in an emoji of several, takes it whole. A match with any of what runs
    /// conceal in it, or of the hidden links, is left out: a mark there would tell what the game hides.
    public static func matchedRanges(
        _ text: String, runs: [ColorRun] = [], hidden: [LinkSpan] = [], query: String
    ) -> [Range<Int>] {
        var starts = matchStarts(text, query: query)
        if starts.isEmpty { return [] }
        let length = query.utf16.count
        let concealed =
            hidden.map { $0.start..<$0.end }
            + ConsoleText.spans(runs.filter { $0.attributes.contains(.concealed) }, length: text.utf16.count)
            .map { $0.start..<$0.end }
        starts.removeAll { start in concealed.contains { $0.overlaps(start..<start + length) } }
        var matched: [Range<Int>] = []
        var next = starts.startIndex
        // The end of the last match that has started
        var end = 0
        var at = 0
        for character in text {
            let after = at + character.utf16.count
            while next < starts.endIndex, starts[next] < after {
                end = starts[next] + length
                next += 1
            }
            if at < end {
                if let last = matched.last, last.upperBound == at {
                    matched[matched.count - 1] = last.lowerBound..<after
                } else {
                    matched.append(at..<after)
                }
            }
            at = after
        }
        return matched
    }

    /// The index of the nearest of texts that holds query, case ignored, above from when up, else below it; nil where
    /// none does. from may be one past either end, to search from the bottom or the top, as desktop's first search
    /// starts at the bottom.
    public static func nextMatchingLine(_ texts: [String], query: String, from: Int, up: Bool) -> Int? {
        if query.isEmpty { return nil }
        let wanted = KotlinText.folded(query.utf16)
        func holds(_ i: Int) -> Bool { KotlinText.index(KotlinText.folded(texts[i].utf16), of: wanted, from: 0) >= 0 }
        if up {
            return stride(from: min(from, texts.count) - 1, through: 0, by: -1).first(where: holds)
        }
        let start = max(from, -1) + 1
        guard start < texts.count else { return nil }
        return (start..<texts.count).first(where: holds)
    }
}
