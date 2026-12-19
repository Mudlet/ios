/// The main console's lines as `ConsoleSearch` numbers them, the session's count of lines added and a text for each
/// line since the oldest one kept, so the number a search finds is that line's `ConsoleLine.id`. A line a script
/// deleted keeps its place as an empty text, which no query is found in, so the lines after it keep their numbers.
struct SearchedLines {
    let texts: [String]
    let linesAdded: Int

    /// lines in the order they came, each `id` under linesAdded
    init(_ lines: [ConsoleLine], linesAdded: Int) {
        self.linesAdded = linesAdded
        guard let first = lines.first?.id else {
            texts = []
            return
        }
        var texts = Array(repeating: "", count: linesAdded - first)
        for line in lines { texts[line.id - first] = line.text }
        self.texts = texts
    }

    /// The text of the line a search found, nil for one not among them
    func text(ofLine line: Int) -> String? {
        let at = line - (linesAdded - texts.count)
        return texts.indices.contains(at) ? texts[at] : nil
    }
}
