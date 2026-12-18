/// One profile's suggestions while the app runs. open loads what store kept; then the session learns from what the
/// input line sends (sent) and what the game shows (linesShown), answers the input as it is typed (inputChanged) and
/// searches through the history (search), forgets a command the player asks it to (forget), and saves what it learned
/// a while after a send or a forget, and on save.
///
/// Every call to suggester and store runs on worker, in the order the calls here were made: a command sent while the
/// saved state still loads is learned on top of it. The calls here come from one thread, the UI's, and return at
/// once; listener and searchListener get the answers on the worker's thread.
///
/// Hidden input (a password) never reaches the session: sentHidden takes no text, and nothing is answered while
/// hiddenChanged says the game hides input, not even a search. An error goes to log and the session carries on in
/// memory; after a failed load it saves nothing, so a file it could not read is not replaced with less. log is never
/// given a command or a game line.
// Unchecked: each var is either the calling thread's or the worker's alone, as marked, and the rest are locked
public final class SuggestionSession: @unchecked Sendable {
    /// How many suggestions an answer has at most
    public static let limit = 5
    /// How many commands a search answers with at most
    public static let searchLimit = 100
    /// How long the input stays unchanged before it is answered
    public static let typingDelayMillis: Int64 = 120
    /// How long after a send or a forget what was learned is saved, at the latest
    public static let saveDelayMillis: Int64 = 5000
    /// How many lines after a send may be its echo
    public static let echoLines = 3

    /// What the suggester answered for input with the cursor at cursor
    public struct Answer: Sendable, Hashable {
        public var input: String
        public var cursor: Int
        public var suggestions: Suggestions

        public init(input: String, cursor: Int, suggestions: Suggestions) {
            self.input = input
            self.cursor = cursor
            self.suggestions = suggestions
        }
    }

    /// The history's commands that query matched, best first
    public struct SearchAnswer: Sendable, Hashable {
        public var query: String
        public var commands: [String]

        public init(query: String, commands: [String]) {
            self.query = query
            self.commands = commands
        }
    }

    private let suggester: any Suggester
    private let store: any SuggestStore
    private let worker: any Worker
    private let log: @Sendable (String, (any Error)?) -> Void
    private let answerLimit: Int
    private let listenerBox = Locked<(@Sendable (Answer) -> Void)?>(nil)
    private let searchListenerBox = Locked<(@Sendable (SearchAnswer) -> Void)?>(nil)
    private let hidden = Locked(false)

    // The calling thread's
    private var opened = false
    private var pendingAnswer: (any Cancellable)?
    private var pendingSearch: (any Cancellable)?

    // The worker's
    private var loadFailed = false
    private var discarded = false
    private var changed = false
    private var savePending = false
    private var echoes: [(text: Units, linesLeft: Int)] = []

    public init(suggester: any Suggester, store: any SuggestStore, worker: any Worker, log: @escaping @Sendable (_ message: String, _ error: (any Error)?) -> Void, limit: Int = SuggestionSession.limit) {
        self.suggester = suggester
        self.store = store
        self.worker = worker
        self.log = log
        answerLimit = limit
    }

    /// Gets each answer, on the worker's thread
    public var listener: (@Sendable (Answer) -> Void)? {
        get { listenerBox.get() }
        set { listenerBox.set(newValue) }
    }

    /// Gets each search's answer, on the worker's thread
    public var searchListener: (@Sendable (SearchAnswer) -> Void)? {
        get { searchListenerBox.get() }
        set { searchListenerBox.set(newValue) }
    }

    /// Loads what the store kept; only the first call does anything
    public func open() {
        if opened { return }
        opened = true
        worker.schedule(0) {
            let result: CommandSuggester.LoadResult?
            do {
                result = try self.store.load().map(self.suggester.load)
            } catch {
                self.loadFailed = true
                self.log("could not load the saved suggestions; nothing is saved until the app restarts", error)
                return
            }
            if let result, !result.recognised || result.skippedLines > 0 {
                self.log("the saved suggestions were damaged: recognised \(result.recognised), \(result.skippedLines) lines skipped", nil)
            }
        }
    }

    /// The input line holds input with the cursor at cursor, in UTF-16 units. It is answered once it has stayed so for
    /// typingDelayMillis: a newer call drops the answer an older one was waiting for.
    public func inputChanged(_ input: String, cursor: Int) {
        dropPendingAnswer()
        if hidden.get() { return }
        pendingAnswer = worker.schedule(Self.typingDelayMillis) {
            guard !self.hidden.get(), let listener = self.listener else { return }
            let at = min(max(cursor, 0), input.utf16.count)
            listener(Answer(input: input, cursor: cursor, suggestions: self.suggester.suggest(input, cursor: at, limit: self.answerLimit)))
        }
    }

    /// Searches the history for query, as CommandSuggester.search does, for at most searchLimit commands. A newer call
    /// drops the answer an older one has not begun on.
    public func search(_ query: String) {
        dropPendingSearch()
        if hidden.get() { return }
        pendingSearch = worker.schedule(0) {
            guard !self.hidden.get(), let listener = self.searchListener else { return }
            listener(SearchAnswer(query: query, commands: self.suggester.search(query, limit: Self.searchLimit)))
        }
    }

    /// Forgets command, as CommandSuggester.forget does, and saves that a while later
    public func forget(_ command: String) {
        worker.schedule(0) {
            self.suggester.forget(command)
            self.learned()
        }
    }

    /// Whether the game hides what is typed (a password). While it does, nothing is answered.
    public func hiddenChanged(_ hidden: Bool) {
        self.hidden.set(hidden)
        if hidden {
            dropPendingAnswer()
            dropPendingSearch()
        }
    }

    private func dropPendingAnswer() {
        pendingAnswer?.cancel()
        pendingAnswer = nil
    }

    private func dropPendingSearch() {
        pendingSearch?.cancel()
        pendingSearch = nil
    }

    /// The input line sent command. The game's echo of it, the next line or one of the two after, is not learned from.
    public func sent(_ command: String) {
        worker.schedule(0) {
            self.suggester.recordSent(command)
            let echo = TextUnits.trim(command.units)
            if !echo.isEmpty { self.echoes.append((echo, Self.echoLines)) }
            self.learned()
        }
    }

    /// The masked field sent something. What it was is not passed: it is kept nowhere, and the command before it no
    /// longer predicts the next one.
    public func sentHidden() {
        worker.schedule(0) {
            self.suggester.recordSent("", hidden: true)
            self.learned()
        }
    }

    /// The game showed lines, oldest first, as plain text. They are learned from in one task: a flood shows hundreds of
    /// lines between two frames.
    public func linesShown(_ lines: [String]) {
        if lines.isEmpty { return }
        worker.schedule(0) {
            for line in lines where !self.isEcho(line) {
                self.suggester.observeLine(line)
            }
        }
    }

    /// Saves now if anything was learned since the last save, as when the app leaves the front
    public func save() {
        worker.schedule(0) { self.saveIfChanged() }
    }

    /// Saves nothing from now on, for a deleted profile: a save already waiting on worker would write the file back
    /// after the app deletes it. A task the caller schedules on worker after this runs after it.
    public func discard() {
        dropPendingAnswer()
        dropPendingSearch()
        worker.schedule(0) { self.discarded = true }
    }

    private func learned() {
        changed = true
        if savePending { return }
        savePending = true
        worker.schedule(Self.saveDelayMillis) {
            self.savePending = false
            self.saveIfChanged()
        }
    }

    private func saveIfChanged() {
        if !changed || loadFailed || discarded { return }
        do {
            try store.save(suggester.save())
            changed = false
        } catch {
            log("could not save the suggestions; trying again after the next send", error)
        }
    }

    // Mudlet echoes a sent command on the console, after the prompt if there is one: the line ends with the command,
    // whole ("n" is not the end of "plain")
    private func isEcho(_ line: String) -> Bool {
        let shown = TextUnits.trimEnd(line.units)
        let match = echoes.firstIndex { echo in
            guard shown.count >= echo.text.count, shown.suffix(echo.text.count).elementsEqual(echo.text) else { return false }
            let before = shown.count - echo.text.count - 1
            return before < 0 || !TextUnits.isLetterOrDigit(shown[before])
        }
        if let match {
            echoes.removeFirst(match + 1)
            return true
        }
        for i in echoes.indices { echoes[i].linesLeft -= 1 }
        echoes.removeAll { $0.linesLeft <= 0 }
        return false
    }
}
