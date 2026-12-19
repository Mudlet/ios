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

    /// The index of the nearest of texts that holds query, case ignored, above from when up, else below it; nil where
    /// none does. from may be one past either end, to search from the bottom or the top, as desktop's first search
    /// starts at the bottom.
    public static func nextMatchingLine(_ texts: [String], query: String, from: Int, up: Bool) -> Int? {
        if query.isEmpty { return nil }
        let wanted = KotlinText.folded(query.utf16)
        func holds(_ i: Int) -> Bool { (0..<texts[i].utf16.count).contains { KotlinText.index(KotlinText.folded(texts[i].utf16), of: wanted, from: $0) == $0 } }
        if up {
            return stride(from: min(from, texts.count) - 1, through: 0, by: -1).first(where: holds)
        }
        let start = max(from, -1) + 1
        guard start < texts.count else { return nil }
        return (start..<texts.count).first(where: holds)
    }
}
