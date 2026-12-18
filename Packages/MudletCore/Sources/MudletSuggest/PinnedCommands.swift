/// One profile's pinned commands: the quick buttons the game screen shows, in the order they were pinned, at most max
/// of them, each once (as same compares them). open loads what store kept; each change is saved at once, whole.
///
/// The list lives on worker, which runs every load, change and save in the order they were asked for, so a pin asked
/// for while the file still loads is added to what it held. The calls here come from one thread and return at once;
/// listener gets the list on the worker's thread.
///
/// Commands come only from what the player sent, which hidden input (a password) never is. An error goes to log, never
/// with a command, and the list carries on in memory; after a failed load nothing is saved, so a file that could not
/// be read is not replaced with less.
// Unchecked: each var is either the calling thread's or the worker's alone, as marked, and listener is locked
public final class PinnedCommands: @unchecked Sendable {
    /// How many commands a profile pins at most
    public static let maxPins = 12
    /// The longest command that can be pinned, in UTF-16 units: CommandSuggester.Config's default maxCommandLength
    public static let maxLength = 256
    /// The saved form's first line, which names it and its version
    public static let header = "mudlet-pins 1"

    public let max: Int
    private let store: any SuggestStore
    private let worker: any Worker
    private let log: @Sendable (String, (any Error)?) -> Void
    private let current = Locked<Listener?>(nil)

    // Swift closures have no identity, so each listener set is boxed: a new box is a new listener
    private final class Listener: Sendable {
        let call: @Sendable ([String]) -> Void
        init(_ call: @escaping @Sendable ([String]) -> Void) { self.call = call }
    }

    // The calling thread's
    private var opened = false

    // The worker's
    private var pins: [String] = []
    private var loadFailed = false
    // The listener that has the list, and which list: one per load or change, so none is told the same list twice
    private var version = 0
    private var told: (listener: Listener, version: Int)?

    public init(store: any SuggestStore, worker: any Worker, log: @escaping @Sendable (_ message: String, _ error: (any Error)?) -> Void, max: Int = PinnedCommands.maxPins) {
        precondition(max > 0, "max \(max)")
        self.store = store
        self.worker = worker
        self.log = log
        self.max = max
    }

    /// Gets the list after the load and after each change, on the worker's thread. A new listener also gets the list as
    /// it is once the tasks asked for before it have run, so one set after the load still gets what was loaded.
    public var listener: (@Sendable ([String]) -> Void)? {
        get { current.get()?.call }
        set {
            current.set(newValue.map(Listener.init))
            if newValue != nil {
                worker.schedule(0) { self.tell() }
            }
        }
    }

    private func tell() {
        guard let to = current.get() else { return }
        if let told, told.listener === to, told.version == version { return }
        told = (to, version)
        to.call(pins)
    }

    /// Loads what the store kept; only the first call does anything
    public func open() {
        if opened { return }
        opened = true
        worker.schedule(0) {
            do {
                if let text = try self.store.load() {
                    let loaded = Self.read(text, max: self.max)
                    self.pins = loaded.commands
                    if !loaded.result.recognised || loaded.result.skippedLines > 0 {
                        self.log("the saved pinned commands were damaged: recognised \(loaded.result.recognised), \(loaded.result.skippedLines) lines skipped", nil)
                    }
                }
            } catch {
                self.loadFailed = true
                self.log("could not load the pinned commands; nothing is saved until the app restarts", error)
            }
            self.version += 1
            self.tell()
        }
    }

    /// Pins command last, unless it is blank, longer than maxLength, already pinned, or max are
    public func pin(_ command: String) {
        worker.schedule(0) {
            let text = String(units: TextUnits.trim(command.units))
            if text.isEmpty || text.utf16.count > Self.maxLength || self.pins.count >= self.max || self.pins.contains(where: { Self.same($0, text) }) {
                return
            }
            self.changed(self.pins + [text])
        }
    }

    /// Unpins command, if it is pinned
    public func unpin(_ command: String) {
        worker.schedule(0) {
            let left = self.pins.filter { !Self.same($0, command) }
            if left.count != self.pins.count { self.changed(left) }
        }
    }

    private func changed(_ now: [String]) {
        pins = now
        version += 1
        tell()
        if loadFailed { return }
        do {
            try store.save(Self.write(now))
        } catch {
            log("could not save the pinned commands; trying again at the next change", error)
        }
    }

    /// Whether a and b are one command, as pinning tells them apart: in case and runs of spaces they are
    public static func same(_ a: String, _ b: String) -> Bool {
        CommandSuggester.normalizeCommand(a) == CommandSuggester.normalizeCommand(b)
    }

    /// commands as text: header, then one command per line, escaped as SuggestCodec escapes a field, so a command with
    /// a line break stays one line
    static func write(_ commands: [String]) -> String {
        var out = header + "\n"
        for command in commands {
            SuggestCodec.escape(&out, command)
            out.append("\n")
        }
        return out
    }

    struct Loaded {
        var commands: [String]
        var result: CommandSuggester.LoadResult
    }

    /// Reads what write wrote, keeping at most max commands. A line that does not unescape, is blank, too long or a
    /// command already read is skipped, and a text whose first line is not header gives no commands.
    static func read(_ text: String, max: Int) -> Loaded {
        let lines = SuggestCodec.readLines(text)
        guard lines.first == header else { return Loaded(commands: [], result: .init(recognised: false, skippedLines: 0)) }
        var commands: [String] = []
        var keys = Set<String>()
        var skipped = 0
        for line in lines.dropFirst() {
            let command = SuggestCodec.unescape(line).map { String(units: TextUnits.trim($0.units)) }
            let key = command.map(CommandSuggester.normalizeCommand)
            if let command, let key, !key.isEmpty, command.utf16.count <= maxLength, commands.count < max, keys.insert(key).inserted {
                commands.append(command)
            } else {
                skipped += 1
            }
        }
        return Loaded(commands: commands, result: .init(recognised: true, skippedLines: skipped))
    }
}
