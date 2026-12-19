import Foundation
import UIKit

/// The device's clipboard as a game script's getClipboardText() and setClipboardText() use it, from whichever thread
/// the engine calls on: UIPasteboard is used on the main thread. The text is the player's or the script's: it is never
/// logged.
enum ScriptClipboard {
    /// How long a read waits for the main thread. The main thread may itself be waiting on the engine's thread (a
    /// synchronous engine call), which waits here for it: past this the script reads an empty clipboard rather than both
    /// waiting forever. Longer than Android's half a second, as iOS may ask the player first whether the app may paste.
    static let readWait: DispatchTimeInterval = .seconds(5)

    /// The clipboard's text, or empty when it holds none or the main thread did not answer in time
    nonisolated static func text() -> String {
        onMain(wait: readWait) {
            // hasStrings asks no permission; reading the string may show iOS's paste prompt
            UIPasteboard.general.hasStrings ? UIPasteboard.general.string ?? "" : ""
        } ?? ""
    }

    nonisolated static func setText(_ text: String) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { UIPasteboard.general.string = text }
        } else {
            // Nothing to wait for: the script goes on as Android's does once its write is sent
            DispatchQueue.main.async { MainActor.assumeIsolated { UIPasteboard.general.string = text } }
        }
    }

    /// body's value, run on the main thread: at once when called there, else waiting at most wait for it; nil when it
    /// did not answer in time.
    nonisolated static func onMain<T: Sendable>(
        wait: DispatchTimeInterval, _ body: @escaping @MainActor @Sendable () -> T
    ) -> T? {
        if Thread.isMainThread { return MainActor.assumeIsolated { body() } }
        let answer = Answer<T>()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            answer.set(MainActor.assumeIsolated { body() })
            done.signal()
        }
        guard done.wait(timeout: .now() + wait) == .success else { return nil }
        return answer.get()
    }

    // Written on the main thread, read on the caller's once the semaphore says it is there
    private final class Answer<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T?

        func set(_ newValue: T) { lock.withLock { value = newValue } }
        func get() -> T? { lock.withLock { value } }
    }
}
