/// The words of the last `window` words of game output, for completing the word at the cursor (what Mudlet's Tab
/// does, but several candidates at once). Adding a line is O(its words); completions is O(distinct words in the
/// window). Not thread-safe; CommandSuggester holds the lock.
final class OutputWords {
    private final class Word {
        var display: String
        var count: Int
        var lastSeen: Int

        init(display: String) {
            self.display = display
            count = 0
            lastSeen = 0
        }
    }

    private let window: Int
    // lower case words, oldest first, from head on
    private var order: [String] = []
    private var head = 0
    private var words: [String: Word] = [:]
    private var seen = 0

    static let maxCompletions = 8

    init(window: Int) {
        self.window = window
    }

    private var orderCount: Int { order.count - head }

    func add(_ line: String) {
        forEachOutputWord(line) { display in
            let key = display.lowercasedAsJava
            let word = words[key] ?? {
                let word = Word(display: display)
                words[key] = word
                return word
            }()
            word.display = display
            word.count += 1
            seen += 1
            word.lastSeen = seen
            order.append(key)
            if orderCount > window {
                let old = order[head]
                head += 1
                if let evicted = words[old] {
                    evicted.count -= 1
                    if evicted.count == 0 { words[old] = nil }
                }
                // Read from head as a queue; what was read is dropped once there is a window of it
                if head > window {
                    order.removeFirst(head)
                    head = 0
                }
            }
        }
    }

    /// The words that start with prefix (ignoring case) and are longer, newest first, each with its recency: 1 for the
    /// newest word in the window, near 0 for the oldest.
    func completions(_ prefix: String, limit: Int = maxCompletions) -> [(word: String, recency: Double)] {
        if words.isEmpty { return [] }
        let p = prefix.units
        let oldest = seen - orderCount
        return words.values
            .filter { $0.display.utf16.count > p.count && TextUnits.hasPrefix($0.display.units, p, ignoreCase: true) }
            .sorted { $0.lastSeen > $1.lastSeen }
            .prefix(limit)
            .map { ($0.display, Double($0.lastSeen - oldest) / Double(orderCount)) }
    }

    func clear() {
        order.removeAll()
        head = 0
        words.removeAll()
    }
}

private let minWordLength = 3

/// Each run of letters, digits, `_`, `'` and `-` in line, as the regular expression `[\p{L}\p{N}_'-]+` finds them,
/// without its leading and trailing `'` and `-`, that is at least minWordLength units long and not all digits.
func forEachOutputWord(_ line: String, _ action: (String) -> Void) {
    let u = line.units
    let apostrophe: UInt16 = 0x27
    let hyphen: UInt16 = 0x2D
    var i = 0
    while i < u.count {
        var start = i
        i = TextUnits.codePointRunEnd(u, from: i, TextUnits.isWordCodePoint)
        if i == start {
            i += TextUnits.codePoint(u, at: i).count
            continue
        }
        var end = i
        while start < end && (u[start] == apostrophe || u[start] == hyphen) { start += 1 }
        while end > start && (u[end - 1] == apostrophe || u[end - 1] == hyphen) { end -= 1 }
        if end - start < minWordLength { continue }
        let display = u[start..<end]
        if !display.allSatisfy(TextUnits.isDigit) { action(String(units: display)) }
    }
}
