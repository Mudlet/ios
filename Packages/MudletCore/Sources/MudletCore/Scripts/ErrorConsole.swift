import Observation

/// The profile's error console (Android's ErrorConsoleClient): its entries as the engine last listed them and those
/// it added since, the oldest first, kept within the engine's caps, and how many of its errors the player has not yet
/// seen. The app's IFrontend passes on errorConsoleEntry and errorConsoleCleared.
@MainActor @Observable
public final class ErrorConsole {
    private let engine: any IEngine

    /// The entries, the oldest first
    public private(set) var entries: [ErrorConsoleEntry] = []
    /// How often it was emptied. An error can come at once after that, so that nobody sees `entries` empty.
    public private(set) var clears = 0
    private var chars = 0
    // The n of the newest entry the player has seen
    private var seen: Int64 = 0

    public init(engine: any IEngine) {
        self.engine = engine
        reload()
    }

    /// How many errors, not debugc() lines, came after the player last looked
    public var unseen: Int { entries.count { !$0.debug && $0.n > seen } }

    /// Reads the whole console again
    public func reload() {
        engine.whenFree("errors") { [weak self] in
            guard let self else { return }
            entries = []
            chars = 0
            add(engine.errorConsole())
        }
    }

    /// An entry the engine added. One numbered no later than the newest held is dropped: an errorConsoleEntry queued
    /// before the first read, as a profile's load errors are behind profileOpened, is in that read already.
    public func entryAdded(_ entry: ErrorConsoleEntry) {
        if let newest = entries.last?.n, entry.n <= newest { return }
        add([entry])
    }

    public func cleared() {
        entries = []
        chars = 0
        clears += 1
    }

    /// The console is attached to the engine and reads it afresh, for what came while it was not. A new instance
    /// numbers its entries from 1 again, so none of them has been seen.
    public func attached(sameInstance: Bool) {
        if !sameInstance { seen = 0 }
        reload()
    }

    /// The player has seen every entry there is
    public func markSeen() {
        seen = max(seen, entries.last?.n ?? 0)
    }

    /// Asks the engine to empty the console, which IFrontend.errorConsoleCleared then says
    public func clear() {
        engine.clearErrorConsole()
    }

    // Within the engine's caps, so that what is appended here holds no more than a whole list would
    private func add(_ added: [ErrorConsoleEntry]) {
        entries += added
        chars += added.reduce(0) { $0 + Self.chars($1) }
        var drop = 0
        while entries.count - drop > EngineLimits.maxErrorConsoleEntries || chars > EngineLimits.maxErrorConsoleChars {
            chars -= Self.chars(entries[drop])
            drop += 1
        }
        if drop > 0 { entries.removeFirst(drop) }
    }

    private static func chars(_ entry: ErrorConsoleEntry) -> Int {
        entry.object.utf16.count + entry.function.utf16.count + entry.event.utf16.count + entry.message.utf16.count
    }

    /// The item an entry names, for its row to open; nil for one Mudlet names none of
    public nonisolated static func item(_ entry: ErrorConsoleEntry) -> ScriptItemKey? {
        guard entry.item > 0, let kind = ScriptItemKind(name: entry.kind) else { return nil }
        return ScriptItemKey(kind, entry.item)
    }
}

extension ScriptItemKind {
    /// The kind as the engine names it in an ErrorConsoleEntry
    public init?(name: String) {
        guard let kind = Self.allCases.first(where: { "\($0)" == name }) else { return nil }
        self = kind
    }
}
