import Foundation

/// What a SuggestionSession needs of a profile's suggestions: CommandSuggester, or a stand-in in a test. The calls are
/// CommandSuggester's, which documents them.
public protocol Suggester: AnyObject, Sendable {
    func recordSent(_ text: String, hidden: Bool)
    func observeLine(_ line: String)
    func suggest(_ input: String, cursor: Int, limit: Int) -> Suggestions
    func search(_ query: String, limit: Int) -> [String]
    func forget(_ command: String)
    func save() -> String
    func load(_ text: String) -> CommandSuggester.LoadResult
}

public extension Suggester {
    func recordSent(_ text: String) {
        recordSent(text, hidden: false)
    }

    func suggest(_ input: String, cursor: Int? = nil, limit: Int = 8) -> Suggestions {
        suggest(input, cursor: cursor ?? input.utf16.count, limit: limit)
    }
}

/// Suggestions for one profile's input line. It learns from what the player sends (recordSent) and what the game
/// shows (observeLine), and answers suggest with candidates from four sources:
///
/// - history, fuzzy matched against the input and ranked by frecency (use count, decayed by age);
/// - with an empty input, the commands the player usually sends after their previous command ("kill rat", then
///   "loot"), and after game lines like the latest ones ("The door is closed.", then "open door"); with an input,
///   those predictions lift the history entries they name;
/// - words from recent game output that complete the word at the cursor.
///
/// Hidden input (a password) goes through `recordSent(text, hidden: true)`, which stores nothing at all. The state
/// stays in memory and in what save writes; nothing here touches the network or the disk.
///
/// Positions in the input (cursor, Suggestion.cursor) count UTF-16 units, as Android's do.
///
/// Thread-safe: every call holds one lock. suggest costs O(H·m) for H history entries of m characters to reject the
/// ones the input is not a subsequence of, plus O(q·m) per entry that matches a q-character input, so call it
/// debounced and off the main thread. recordSent is O(1) amortised, plus O(H + K) for K prediction keys when the
/// history is full and one entry is evicted.
// Unchecked: every var is read and written under lock
public final class CommandSuggester: Suggester, @unchecked Sendable {
    /// The caps that bound memory and the saved state, and the frecency half-life
    public struct Config: Sendable, Hashable {
        /// Commands kept; the least frecent goes first
        public var maxHistory = 5000
        /// Longer commands, in UTF-16 units, are not recorded
        public var maxCommandLength = 256
        /// Previous commands (and first words) whose successors are counted
        public var maxSequenceKeys = 4000
        /// Game lines whose successors are counted
        public var maxLineKeys = 2000
        /// Successors counted per previous command or game line
        public var maxNextPerKey = 8
        /// How many words of recent output offer completions
        public var outputWordWindow = 2000
        /// How many of the game lines since the last send predict the next one
        public var lineContext = 3
        /// How long until a use counts half in the frecency
        public var halfLifeMillis: Int64 = 7 * 24 * 60 * 60 * 1000

        public init(maxHistory: Int = 5000, maxCommandLength: Int = 256, maxSequenceKeys: Int = 4000, maxLineKeys: Int = 2000, maxNextPerKey: Int = 8, outputWordWindow: Int = 2000, lineContext: Int = 3, halfLifeMillis: Int64 = 7 * 24 * 60 * 60 * 1000) {
            precondition(maxHistory > 0 && maxCommandLength > 0 && maxSequenceKeys > 0 && maxLineKeys > 0)
            precondition(maxNextPerKey > 0 && outputWordWindow > 0 && lineContext > 0 && halfLifeMillis > 0)
            self.maxHistory = maxHistory
            self.maxCommandLength = maxCommandLength
            self.maxSequenceKeys = maxSequenceKeys
            self.maxLineKeys = maxLineKeys
            self.maxNextPerKey = maxNextPerKey
            self.outputWordWindow = outputWordWindow
            self.lineContext = lineContext
            self.halfLifeMillis = halfLifeMillis
        }
    }

    /// What load made of a saved text
    public struct LoadResult: Sendable, Hashable {
        /// False when the text was not save's format or version: the state is then empty
        public var recognised: Bool
        /// Lines that did not parse and were skipped
        public var skippedLines: Int

        public init(recognised: Bool, skippedLines: Int) {
            self.recognised = recognised
            self.skippedLines = skippedLines
        }
    }

    final class HistoryEntry {
        var text: String {
            didSet { matchable = FuzzyMatch.Candidate(text) }
        }
        var weight: Double
        var weightAt: Int64
        var count: Int
        // The text as each suggestion matches it, kept: worked out for each of thousands of entries at each keystroke,
        // it took most of the time of a suggest
        private(set) var matchable: FuzzyMatch.Candidate

        init(text: String, weight: Double, weightAt: Int64, count: Int) {
            self.text = text
            matchable = FuzzyMatch.Candidate(text)
            self.weight = weight
            self.weightAt = weightAt
            self.count = count
        }
    }

    private let config: Config
    private let clock: @Sendable () -> Int64
    private let lock = NSLock()

    // normalised command -> entry, and the commands in the order first sent, so that a save lists them the same way
    // each time and a load keeps the order
    private var history: [String: HistoryEntry] = [:]
    private var historyOrder: [String] = []
    private let sequences: TransitionTable
    private let lineResponses: TransitionTable
    private let outputWords: OutputWords
    // the normalised previous command, nil after hidden input or before the first send
    private var previous: String?
    // normalised game lines since the last send, newest last
    private var recentLines: [String] = []

    public init(config: Config = Config(), clock: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.config = config
        self.clock = clock
        sequences = TransitionTable(maxKeys: config.maxSequenceKeys, maxNextPerKey: config.maxNextPerKey)
        lineResponses = TransitionTable(maxKeys: config.maxLineKeys, maxNextPerKey: config.maxNextPerKey)
        outputWords = OutputWords(window: config.outputWordWindow)
    }

    /// Learns from a command the player sent. With hidden (the game asked for a password) nothing is stored, and the
    /// next command is not linked to the one before the hidden input either.
    public func recordSent(_ text: String, hidden: Bool) {
        lock.withLock {
            if hidden {
                previous = nil
                recentLines.removeAll()
                return
            }
            let display = String(units: TextUnits.trim(text.units))
            let key = Self.normalizeCommand(display)
            if key.isEmpty || display.utf16.count > config.maxCommandLength { return }
            let now = clock()
            if let entry = history[key] {
                entry.weight = decayed(entry, now) + 1
                entry.weightAt = now
                entry.count += 1
                entry.text = display
            } else {
                history[key] = HistoryEntry(text: display, weight: 1, weightAt: now, count: 1)
                historyOrder.append(key)
                if history.count > config.maxHistory { evictHistory(now) }
            }
            if let previous {
                sequences.add(Self.sequenceKey + previous, key)
                sequences.add(Self.firstWordKey + Self.firstWord(previous), key)
            }
            for line in recentLines { lineResponses.add(line, key) }
            previous = key
            recentLines.removeAll()
        }
    }

    /// Learns from a line the game showed: its words for completion, and it as context for the next send
    public func observeLine(_ line: String) {
        lock.withLock {
            outputWords.add(line)
            guard let key = Self.normalizeLine(line) else { return }
            recentLines.removeAll { $0 == key }
            recentLines.append(key)
            if recentLines.count > config.lineContext { recentLines.removeFirst(recentLines.count - config.lineContext) }
        }
    }

    /// The candidates for input with the cursor at cursor, best first, at most limit
    public func suggest(_ input: String, cursor: Int, limit: Int) -> Suggestions {
        let typed = input.units
        precondition((0...typed.count).contains(cursor), "cursor \(cursor) outside the input")
        precondition(limit >= 0, "negative limit \(limit)")
        return lock.withLock {
            let now = clock()
            let predicted = predictions()
            var best: [String: Suggestion] = [:]

            func offer(_ s: Suggestion) {
                if s.text == input { return }
                if let old = best[s.text], s.score <= old.score { return }
                best[s.text] = s
            }

            func offerCommand(_ text: String, _ source: SuggestionSource, _ score: Double) {
                offer(Suggestion(text: text, cursor: text.utf16.count, label: text, kind: .command, source: source, score: score))
            }

            if TextUnits.isBlank(typed) {
                for (key, prediction) in predicted {
                    offerCommand(history[key]?.text ?? key, prediction.source, Self.predictionWeight * prediction.score)
                }
                for (key, entry) in history where predicted[key] == nil {
                    offerCommand(entry.text, .history, frecencyScore(entry, now))
                }
            } else {
                let query = FuzzyMatch.Query(typed)
                for (key, entry) in history {
                    guard let match = FuzzyMatch.score(query, entry.matchable) else { continue }
                    let prediction = predicted[key]
                    let score = match + frecencyScore(entry, now) + Self.contextWeight * (prediction?.score ?? 0)
                    let source = prediction.map { $0.score >= Self.contextSourceMin ? $0.source : .history } ?? .history
                    offerCommand(entry.text, source, score)
                }
                wordCompletions(typed, cursor).forEach(offer)
            }
            let items = best.values.sorted {
                $0.score != $1.score ? $0.score > $1.score : TextUnits.precedes($0.text, $1.text)
            }
            return Suggestions.of(input, cursor: cursor, items: Array(items.prefix(limit)))
        }
    }

    /// The history's commands that query matches, as suggest matches them (a loose subsequence, ranked by the match
    /// and frecency), best first, at most limit; for a blank query every command, most frecent first. Unlike suggest it
    /// offers only what was sent: no predictions lift an entry and no words from the output are added.
    public func search(_ query: String, limit: Int) -> [String] {
        precondition(limit >= 0, "negative limit \(limit)")
        return lock.withLock {
            let now = clock()
            let q = FuzzyMatch.Query(TextUnits.trim(query.units))
            let scored = history.values.compactMap { entry -> (String, Double)? in
                guard let match = FuzzyMatch.score(q, entry.matchable) else { return nil }
                return (entry.text, match + frecencyScore(entry, now))
            }
            return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : TextUnits.precedes($0.0, $1.0) }.prefix(limit).map(\.0)
        }
    }

    /// Forgets a command: its history entry and every prediction of it
    public func forget(_ command: String) {
        lock.withLock {
            let key = Self.normalizeCommand(command)
            removeHistory(key)
            sequences.removeNext(key)
            sequences.removeKey(Self.sequenceKey + key)
            lineResponses.removeNext(key)
            if previous == key { previous = nil }
        }
    }

    /// Forgets everything this profile learned
    public func clear() {
        lock.withLock { clearLocked() }
    }

    private func clearLocked() {
        history.removeAll()
        historyOrder.removeAll()
        sequences.clear()
        lineResponses.clear()
        outputWords.clear()
        previous = nil
        recentLines.removeAll()
    }

    /// What was learned, for load: the history, the predictions and the previous command, but not the session's output
    /// words or game lines
    public func save() -> String {
        lock.withLock {
            SuggestCodec.write(history: historyOrder.compactMap { history[$0] }, previous: previous, sequences: sequences, lines: lineResponses)
        }
    }

    /// Replaces the state with what save wrote. Lines that do not parse are skipped, and a text of another format or
    /// version leaves the state empty; the caps apply as entries are read.
    public func load(_ text: String) -> LoadResult {
        lock.withLock {
            clearLocked()
            let result = SuggestCodec.read(text) { record in
                switch record {
                case let .history(text, count, weight, weightAt):
                    let key = Self.normalizeCommand(text)
                    if !key.isEmpty && text.utf16.count <= config.maxCommandLength && history[key] == nil {
                        history[key] = HistoryEntry(text: text, weight: weight, weightAt: weightAt, count: count)
                        historyOrder.append(key)
                    }
                case let .previous(key):
                    let normalized = Self.normalizeCommand(key)
                    previous = normalized.isEmpty ? nil : normalized
                case let .sequence(key, next, count):
                    sequences.restore(key, next, count)
                case let .line(key, next, count):
                    lineResponses.restore(key, next, count)
                }
            }
            let now = clock()
            while history.count > config.maxHistory { evictHistory(now) }
            return result
        }
    }

    var historySize: Int { lock.withLock { history.count } }

    private struct Prediction {
        var score: Double
        var source: SuggestionSource
        var best: Double
    }

    // normalised command -> how strongly the previous command and the recent lines predict it, 0 to about 3
    private func predictions() -> [String: Prediction] {
        var result: [String: Prediction] = [:]

        func add(_ next: String, _ p: Double, _ source: SuggestionSource) {
            var entry = result[next] ?? Prediction(score: 0, source: source, best: 0)
            entry.score += p
            if p > entry.best {
                entry.best = p
                entry.source = source
            }
            result[next] = entry
        }

        if let previous {
            for (next, p) in sequences.probabilities(Self.sequenceKey + previous) { add(next, Self.fullWeight * p, .sequence) }
            for (next, p) in sequences.probabilities(Self.firstWordKey + Self.firstWord(previous)) { add(next, Self.wordWeight * p, .sequence) }
        }
        var weight = 1.0
        for line in recentLines.reversed() {
            for (next, p) in lineResponses.probabilities(line) { add(next, weight * p, .line) }
            weight *= Self.lineDecay
        }
        return result
    }

    private func wordCompletions(_ input: Units, _ cursor: Int) -> [Suggestion] {
        var start = cursor
        while start > 0 && !TextUnits.isWhitespace(input[start - 1]) { start -= 1 }
        var end = cursor
        while end < input.count && !TextUnits.isWhitespace(input[end]) { end += 1 }
        let prefix = String(units: input[start..<cursor])
        if prefix.isEmpty { return [] }
        let whole = Array(input[start..<end])
        let penalty = start == 0 ? Self.firstWordPenalty : 0
        return outputWords.completions(prefix)
            .filter { !TextUnits.equalIgnoringCase($0.word.units, whole) }
            .map { word, recency in
                let text = String(units: input[0..<start]) + word + String(units: input[end...])
                return Suggestion(text: text, cursor: start + word.utf16.count, label: word, kind: .word, source: .output, score: Self.wordBase + Self.wordRecency * recency - penalty)
            }
    }

    private func decayed(_ entry: HistoryEntry, _ now: Int64) -> Double {
        let age = max(0, now - entry.weightAt)
        return entry.weight * exp(-Self.ln2 * Double(age) / Double(config.halfLifeMillis))
    }

    private func frecencyScore(_ entry: HistoryEntry, _ now: Int64) -> Double {
        Self.frecencyWeight * log(1 + decayed(entry, now))
    }

    private func removeHistory(_ key: String) {
        guard history.removeValue(forKey: key) != nil else { return }
        historyOrder.removeAll { $0 == key }
    }

    private func evictHistory(_ now: Int64) {
        guard let victim = history.min(by: { decayed($0.value, now) < decayed($1.value, now) })?.key else { return }
        removeHistory(victim)
        sequences.removeNext(victim)
        sequences.removeKey(Self.sequenceKey + victim)
        lineResponses.removeNext(victim)
    }

    static let sequenceKey = "c:"
    static let firstWordKey = "w:"
    static let fullWeight = 1.0
    static let wordWeight = 0.4
    static let lineDecay = 0.5
    static let predictionWeight = 100.0
    static let contextWeight = 40.0
    static let contextSourceMin = 0.25
    static let frecencyWeight = 8.0
    static let wordBase = 60.0
    static let wordRecency = 20.0
    static let firstWordPenalty = 20.0
    static let ln2 = log(2.0)
    private static let maxLineWords = 16
    private static let minLineLetters = 3

    /// Trimmed, lower case, runs of white space as one space: "Kill  Rat" and "kill rat" are one command
    public static func normalizeCommand(_ text: String) -> String {
        let u = TextUnits.trim(text.units)
        var out: Units = []
        out.reserveCapacity(u.count)
        var i = 0
        while i < u.count {
            let (cp, count) = TextUnits.codePoint(u, at: i)
            if TextUnits.isWhiteSpaceCodePoint(cp) {
                i = TextUnits.codePointRunEnd(u, from: i, TextUnits.isWhiteSpaceCodePoint)
                out.append(0x20)
            } else {
                out.append(contentsOf: u[i..<i + count])
                i += count
            }
        }
        return String(units: out).lowercasedAsJava
    }

    static func firstWord(_ normalized: String) -> String {
        normalized.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? normalized
    }

    /// A game line as a key that recurs: lower case, numbers as "#", and capitalised words after the first as "*",
    /// since those are mostly names: "Ann hits Bob for 12." gives "ann hits * for #.". nil for a line with too few
    /// letters to mean much (a bare prompt like "<120 45>").
    public static func normalizeLine(_ line: String) -> String? {
        let text = TextUnits.trim(line.units)
        var key: Units = []
        key.reserveCapacity(text.count)
        var words = 0
        var i = 0
        while i < text.count && words < maxLineWords {
            let start = i
            i = TextUnits.codePointRunEnd(text, from: i) { !TextUnits.isWhiteSpaceCodePoint($0) }
            if i == start {
                i += TextUnits.codePoint(text, at: i).count
                continue
            }
            if words > 0 { key.append(0x20) }
            if words > 0 && TextUnits.isUpperCase(text[start]) {
                var letters = start
                while letters < i && TextUnits.isLetter(text[letters]) { letters += 1 }
                key.append(0x2A)
                key.append(contentsOf: text[letters..<i])
            } else {
                appendDigitRunsAsHash(&key, String(units: text[start..<i]).lowercasedAsJava.units)
            }
            words += 1
        }
        return key.lazy.filter(TextUnits.isLetter).count >= minLineLetters ? String(units: key) : nil
    }

    private static func appendDigitRunsAsHash(_ out: inout Units, _ word: Units) {
        var inDigits = false
        var i = 0
        while i < word.count {
            let (cp, count) = TextUnits.codePoint(word, at: i)
            let digit = TextUnits.isDigitCodePoint(cp)
            if !digit {
                out.append(contentsOf: word[i..<i + count])
            } else if !inDigits {
                out.append(0x23)
            }
            inDigits = digit
            i += count
        }
    }
}
