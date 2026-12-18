import Foundation
@testable import MudletSuggest

/// A Worker on a clock the test moves: advance runs what falls due, in order
final class FakeWorker: Worker, @unchecked Sendable {
    private(set) var now: Int64 = 0
    private var scheduled = 0

    private final class Task: Cancellable, @unchecked Sendable {
        let due: Int64
        let order: Int
        let run: () -> Void
        var cancelled = false

        init(due: Int64, order: Int, run: @escaping () -> Void) {
            self.due = due
            self.order = order
            self.run = run
        }

        func cancel() { cancelled = true }
    }

    private var tasks: [Task] = []

    func schedule(_ delayMillis: Int64, _ task: @escaping @Sendable () -> Void) -> any Cancellable {
        let t = Task(due: now + delayMillis, order: scheduled, run: task)
        scheduled += 1
        tasks.append(t)
        return t
    }

    func advance(_ millis: Int64 = 0) {
        let end = now + millis
        while let next = tasks.filter({ !$0.cancelled && $0.due <= end }).min(by: { ($0.due, $0.order) < ($1.due, $1.order) }) {
            tasks.removeAll { $0 === next }
            now = next.due
            next.run()
        }
        tasks.removeAll { $0.cancelled }
        now = end
    }

    var pending: Int { tasks.filter { !$0.cancelled }.count }
}

struct StoreError: Error, CustomStringConvertible {
    var description: String
}

/// A SuggestStore in memory, which fails a load or a save when told to
final class MemoryStore: SuggestStore, @unchecked Sendable {
    var text: String?
    var failLoad = false
    var failSave = false
    var saves = 0

    init(_ text: String? = nil) {
        self.text = text
    }

    func load() throws -> String? {
        if failLoad { throw StoreError(description: "no access") }
        return text
    }

    func save(_ text: String) throws {
        if failSave { throw StoreError(description: "disk full") }
        self.text = text
        saves += 1
    }
}

/// What a listener got, for a test on one thread to read back
final class Recorder<T>: @unchecked Sendable {
    var all: [T] = []
    func add(_ value: T) { all.append(value) }
}

/// The milliseconds a CommandSuggester under test reads, moved by the test
final class TestClock: @unchecked Sendable {
    var now: Int64

    init(_ now: Int64) {
        self.now = now
    }
}

func temporaryDirectory(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func fileNames(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
}
