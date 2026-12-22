import Foundation
import Observation

/// Why this device is not playing through the PC it is paired with.
public enum RemoteFailure: Error, Sendable, Hashable {
    /// The introducing server could not be reached, with why, in English, for the log
    case noServer(String)
    /// The PC is not at the introducing server, or did not answer: it is off, or its phones were forgotten
    case noAnswer
    /// The PC answered, but no direct path between it and this device was found. There is no relay
    case noPath
    /// The PC refused the pairing's proof
    case notPaired
    /// Another certificate than the paired PC's answered, so it was not trusted
    case wrongPC
    /// The PC's Mudlet speaks another version of the protocol
    case otherVersion
    /// The channel opened and soon ended: Mudlet was closed there, or, where it is too old to say `replaced`, another
    /// phone took this one's place
    case ended
    /// Another phone plays through the PC in this one's place. Not tried again until the player asks,
    /// or comes back to the game's screen
    case replaced
    /// Anything else, with what is known of it, in English, for the log
    case failed(String)
}

/// How a channel to the paired PC is opened. How the two find each other is all this one's: what plays on the channel
/// is the same whichever way it was opened.
public protocol RemoteWayIn: Sendable {
    /// A channel to the paired PC, open and proved at both ends, so that the `hello` may be sent: the PC's certificate
    /// is the pairing's, and the PC has taken this device's proof. Throws `RemoteFailure`, or ends soon once its task
    /// is cancelled, leaving nothing open.
    func open() async throws -> any RemoteChannel
}

/// A data channel, each message one JSON object's text.
public protocol RemoteChannel: Sendable {
    /// What the PC sends, from the first, in order; finished once the channel has ended at either end. Read once
    var messages: AsyncStream<String> { get }
    /// False when the channel is not open
    func send(_ text: String) -> Bool
    func close()
}

/// Plays through the PC while started: opens a channel, says `hello` with the last line had, hands on what comes, and
/// opens another when it ends, as Android's `EngineLink` over its `RemoteConnector` does. `RemotePlay` starts it as
/// a first screen shows the game and stops it as the last goes: the PC keeps the game going meanwhile, and each `hello`
/// brings only the lines missed. One started goes on until it is stopped, though nothing else holds it.
@MainActor @Observable
public final class RemoteLink {
    /// How long it waits; the defaults are Android's (its docs/protocol.md)
    public struct Timing: Sendable {
        /// WebRTC tells of a path that is gone only after 18 to 30 s, so the PC is pinged this often, and the path taken
        /// for gone after `missedPings` without a word. Mudlet answers between its other work, which can hold it up
        public var ping = Duration.seconds(3)
        public var missedPings = 3
        /// A channel that ends sooner is a failed attempt: of two phones that take the one place from each other, each
        /// then waits longer every time. More than the longest wait, or they would never wait it
        public var settled = Duration.seconds(60)
        /// The wait after that many failed attempts in a row
        public var retry: @Sendable (_ attempt: Int) -> Duration = Timing.doubling

        public init() {}

        /// A second, then twice as long each time, up to half a minute
        @Sendable public static func doubling(_ attempt: Int) -> Duration {
            min(.seconds(1 << min(max(attempt - 1, 0), 5)), .seconds(30))
        }
    }

    public enum State: Sendable, Hashable {
        case stopped
        /// Opening a channel, or waiting to try again, after the last attempt's failure or none
        case connecting(after: RemoteFailure?)
        case attached
    }

    public private(set) var state = State.stopped {
        didSet { if state != oldValue { onState(state) } }
    }
    /// Called with each change of `state`, but for `stop()`'s
    public var onState: (State) -> Void = { _ in }
    /// Called with each message of a channel whose `hello` was answered, that answer first; `sameInstance` is whether
    /// it came from the run of the PC's engine that this device has lines of
    public var onMessage: (_ message: RemoteMessage, _ sameInstance: Bool) -> Void = { _, _ in }

    private let wayIn: any RemoteWayIn
    private let timing: Timing
    private var have: RemoteRequest.Position?
    private var run: Run?

    /// What is one start's own, as a stopped one can still be ending when the next begins
    @MainActor
    private final class Run {
        var task: Task<Void, Never>?
        var channel: (any RemoteChannel)?
        var wait: Task<Void, Never>?
        var retryAsked = false
        var stopped = false
        // Of the channel under way: whether anything has come since the last ping, and whether the PC has said hello
        var heard = false
        var greeted = false
    }

    public init(wayIn: any RemoteWayIn, timing: Timing = Timing()) {
        self.wayIn = wayIn
        self.timing = timing
    }

    public func start() {
        guard run == nil else { return }
        let run = Run()
        self.run = run
        run.task = Task { await self.play(run) }
        // Last, as what is told of it may stop the link
        state = .connecting(after: nil)
    }

    /// Ends the channel at once; nothing is called after it returns until the next `start()`, which picks up after the
    /// last line had.
    public func stop() {
        if let run {
            run.stopped = true
            run.task?.cancel()
            run.wait?.cancel()
            run.channel?.close()
        }
        run = nil
        let told = onState
        onState = { _ in }
        state = .stopped
        onState = told
    }

    /// Tries again now rather than once the wait after a failure is over, that of an attempt under way too. The failure
    /// goes from `state`, so that the same one again is a change.
    public func retry() {
        guard let run, case .connecting = state else { return }
        run.retryAsked = true
        run.wait?.cancel()
        state = .connecting(after: nil)
    }

    /// Whether it went on the channel; false while there is none.
    @discardableResult
    public func send(_ request: RemoteRequest) -> Bool {
        guard state == .attached, let channel = run?.channel else { return false }
        return channel.send(request.json)
    }

    private func play(_ run: Run) async {
        var attempt = 0
        while !run.stopped {
            var opened: ContinuousClock.Instant?
            var failure: RemoteFailure
            do {
                let channel = try await wayIn.open()
                // stop() did not know of this one
                guard !run.stopped else { return channel.close() }
                opened = .now
                run.channel = channel
                failure = await play(channel, in: run)
                channel.close()
                run.channel = nil
            } catch let error as RemoteFailure {
                failure = error
            } catch {
                failure = .failed(String(describing: error))
            }
            guard !run.stopped else { return }
            if failure == .replaced {
                attempt = 0
                state = .connecting(after: failure)
                // The two would take the one place from each other for as long as both are open
                if !run.stopped { _ = await waited(nil, in: run) }
            } else if let opened, opened.duration(to: .now) >= timing.settled {
                attempt = 0
                state = .connecting(after: nil)
            } else {
                attempt += 1
                state = .connecting(after: failure)
                if !run.stopped, await waited(timing.retry(attempt), in: run) { attempt = 0 }
            }
        }
    }

    /// True when `retry()` ended the wait, or was asked before it. With no time it is the only end but `stop()`.
    private func waited(_ time: Duration?, in run: Run) async -> Bool {
        if !run.retryAsked {
            let wait = Task<Void, Never> { try? await Task.sleep(for: time ?? .seconds(Int64(UInt32.max))) }
            run.wait = wait
            await wait.value
            run.wait = nil
        }
        defer { run.retryAsked = false }
        return run.retryAsked
    }

    /// Plays on the channel until it ends, and says why it did.
    private func play(_ channel: any RemoteChannel, in run: Run) async -> RemoteFailure {
        guard channel.send(RemoteRequest.hello(have: have).json) else { return .ended }
        // Read off the main actor, as a phone's first attach can be sent a hundred thousand lines
        let (read, reader) = AsyncStream.makeStream(of: Result<RemoteMessage, any Error>.self)
        let reading = Task.detached {
            for await text in channel.messages { reader.yield(Result { try RemoteMessage(json: text) }) }
            reader.finish()
        }
        defer { reading.cancel() }

        run.heard = false
        run.greeted = false
        let watch = Task {
            var silent = 0
            while (try? await Task.sleep(for: timing.ping)) != nil {
                silent = run.heard ? 0 : silent + 1
                run.heard = false
                if silent >= timing.missedPings { return channel.close() }
                // Not before the PC's hello, until when it refuses a ping
                if run.greeted { _ = channel.send(RemoteRequest.ping(0).json) }
            }
        }
        defer { watch.cancel() }

        var sameInstance: Bool?
        for await result in read {
            guard !run.stopped else { return .ended }
            run.heard = true
            let message: RemoteMessage
            do {
                message = try result.get()
            } catch {
                // Without the message: it may hold the game's text
                return .failed("a message from the PC could not be read")
            }
            // Before the hello too, where the other phone's channel opened as soon as this one's had
            if case .replaced = message { return .replaced }
            guard let same = sameInstance else {
                guard case .hello(let instance) = message else {
                    if case .error = message { return .otherVersion }
                    return .failed("the PC answered the hello with something else")
                }
                let same = have?.instance == instance
                sameInstance = same
                run.greeted = true
                run.retryAsked = false
                state = .attached
                // What is told of it may stop the link: the PC's new run is then news for the next start
                guard !run.stopped else { return .ended }
                if !same { have = .init(instance: instance, lastSeq: 0) }
                onMessage(message, same)
                continue
            }
            // Not from synced's too, as Android's does: where the channel is slow, Mudlet sends the last of a long
            // scrollback after it, and a channel that ended in between would leave those lines never asked for
            if case .line(let seq, _, _, _, _, _) = message { have?.lastSeq = seq }
            onMessage(message, same)
        }
        return .ended
    }
}
