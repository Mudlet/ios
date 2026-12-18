import Foundation

/// Runs tasks one at a time, in the order they fall due, on a thread of its own
public protocol Worker: Sendable {
    /// Runs task delayMillis from now, after the tasks due before it; the result cancels it until it begins
    @discardableResult
    func schedule(_ delayMillis: Int64, _ task: @escaping @Sendable () -> Void) -> any Cancellable
}

public protocol Cancellable: Sendable {
    func cancel()
}

/// A Worker on a serial dispatch queue. Tasks due now run in the order they were scheduled; a delayed one joins the
/// queue when it falls due.
public final class QueueWorker: Worker {
    private let queue: DispatchQueue

    public init(label: String) {
        queue = DispatchQueue(label: label, qos: .utility)
    }

    // Unchecked: DispatchWorkItem's cancel() is thread-safe, but Linux's Dispatch does not mark it Sendable
    private struct Item: Cancellable, @unchecked Sendable {
        let item: DispatchWorkItem
        func cancel() { item.cancel() }
    }

    @discardableResult
    public func schedule(_ delayMillis: Int64, _ task: @escaping @Sendable () -> Void) -> any Cancellable {
        let item = DispatchWorkItem(block: task)
        if delayMillis <= 0 {
            queue.async(execute: item)
        } else {
            queue.asyncAfter(deadline: .now() + .milliseconds(Int(delayMillis)), execute: item)
        }
        return Item(item: item)
    }
}

/// A value read and written from more than one thread, under a lock
// Unchecked: value is read and written under lock
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func get() -> Value { lock.withLock { value } }
    func set(_ newValue: Value) { lock.withLock { value = newValue } }
}
