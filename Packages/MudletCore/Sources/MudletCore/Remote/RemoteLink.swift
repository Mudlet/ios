import Foundation

/// Why this device is not playing through the PC it is paired with.
public enum RemoteFailure: Error, Sendable, Hashable {
    /// Nothing answered for the PC: it is off, out of reach, or no longer knows the pairing
    case noAnswer
    /// The PC refused the pairing's proof
    case notPaired
    /// Another certificate than the paired PC's answered, so it was not trusted
    case wrongPC
    /// The PC's Mudlet speaks another version of the protocol
    case otherVersion
    /// The channel opened and soon ended: Mudlet was closed there, or another phone took this one's place
    case ended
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
/// opens another when it ends, as Android's `EngineLink` over its `RemoteConnector` does. The app starts it as the
/// game's screen comes to the front and stops it as it leaves: the PC keeps the game going meanwhile, and each `hello`
/// brings only the lines missed.
@MainActor
public final class RemoteLink {
    /// How long it waits; the defaults are Android's (its docs/protocol.md)
    public struct Timing: Sendable {
        /// WebRTC tells of a path that is gone only after 18 to 30 s, so the PC is pinged this often, and the path taken
        /// for gone after `missedPings` without a word. Mudlet answers between its other work, which can hold it up
        public var ping = Duration.seconds(3)
        public var missedPings = 3
        /// A channel that ends sooner is a failed attempt: of two phones that take the one place from each other, each
        /// then waits longer every time. More than `longestRetry`, or they would never wait it
        public var settled = Duration.seconds(60)
        public var firstRetry = Duration.seconds(1)
        public var longestRetry = Duration.seconds(30)

        public init() {}

        /// The wait after that many failed attempts in a row, twice as long each time
        public func retry(after attempt: Int) -> Duration {
            min(firstRetry * (1 << min(max(attempt - 1, 0), 16)), longestRetry)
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
    private var running: Task<Void, Never>?
    private var channel: (any RemoteChannel)?
    private var wait: Task<Void, Never>?
    private var retryAsked = false

    public init(wayIn: any RemoteWayIn, timing: Timing = Timing()) {
        self.wayIn = wayIn
        self.timing = timing
    }

    public func start() {
        guard running == nil else { return }
        state = .connecting(after: nil)
        retryAsked = false
        running = Task { [weak self] in await self?.run() }
    }

    /// Ends the channel at once; nothing is called after it returns until the next `start()`, which picks up after the
    /// last line had.
    public func stop() {
        running?.cancel()
        running = nil
        wait?.cancel()
        channel?.close()
        channel = nil
        let told = onState
        onState = { _ in }
        state = .stopped
        onState = told
    }

    /// Tries again now rather than once the wait after a failure is over, that of an attempt under way too. The failure
    /// goes from `state`, so that the same one again is a change.
    public func retry() {
        guard case .connecting = state else { return }
        retryAsked = true
        wait?.cancel()
        state = .connecting(after: nil)
    }

    /// Whether it went on the channel; false while there is none.
    @discardableResult
    public func send(_ request: RemoteRequest) -> Bool {
        guard state == .attached, let channel else { return false }
        return channel.send(request.json)
    }

    private func run() async {
        var attempt = 0
        while !Task.isCancelled {
            var opened: ContinuousClock.Instant?
            var failure: RemoteFailure
            do {
                let channel = try await wayIn.open()
                // Stopped meanwhile: stop() did not know of this one
                guard !Task.isCancelled else { return channel.close() }
                opened = .now
                self.channel = channel
                failure = await play(channel)
                channel.close()
                guard !Task.isCancelled else { return }
                self.channel = nil
            } catch let error as RemoteFailure {
                failure = error
            } catch {
                failure = .failed(String(describing: error))
            }
            guard !Task.isCancelled else { return }
            if let opened, opened.duration(to: .now) >= timing.settled {
                attempt = 0
                state = .connecting(after: nil)
                continue
            }
            attempt += 1
            state = .connecting(after: failure)
            if await waited(timing.retry(after: attempt)) { attempt = 0 }
        }
    }

    /// True when `retry()` ended the wait.
    private func waited(_ time: Duration) async -> Bool {
        defer { retryAsked = false }
        if retryAsked { return true }
        let wait = Task<Void, Never> { try? await Task.sleep(for: time) }
        self.wait = wait
        await wait.value
        // Not a wait of a start() since a stop()
        if self.wait == wait { self.wait = nil }
        return retryAsked
    }

    /// Plays on the channel until it ends, and says why it did.
    private func play(_ channel: any RemoteChannel) async -> RemoteFailure {
        guard channel.send(RemoteRequest.hello(have: have).json) else { return .ended }
        // Read off the main actor, as a phone's first attach can be sent a hundred thousand lines
        let (read, reader) = AsyncStream.makeStream(of: Result<RemoteMessage, any Error>.self)
        let reading = Task.detached {
            for await text in channel.messages { reader.yield(Result { try RemoteMessage(json: text) }) }
            reader.finish()
        }
        defer { reading.cancel() }

        var heard = false
        var sameInstance: Bool?
        let watch = Task {
            var silent = 0
            while (try? await Task.sleep(for: timing.ping)) != nil {
                silent = heard ? 0 : silent + 1
                heard = false
                if silent >= timing.missedPings { return channel.close() }
                // Not before the PC's hello, until when it refuses a ping
                if sameInstance != nil { _ = channel.send(RemoteRequest.ping.json) }
            }
        }
        defer { watch.cancel() }

        for await result in read {
            guard !Task.isCancelled else { return .ended }
            heard = true
            let message: RemoteMessage
            do {
                message = try result.get()
            } catch {
                // Without the message: it may hold the game's text
                return .failed("a message from the PC could not be read")
            }
            guard let same = sameInstance else {
                guard case .hello(let instance) = message else {
                    if case .error = message { return .otherVersion }
                    return .failed("the PC answered the hello with something else")
                }
                let same = have?.instance == instance
                if !same { have = .init(instance: instance, lastSeq: 0) }
                sameInstance = same
                retryAsked = false
                state = .attached
                // What is told of it may stop the link
                guard !Task.isCancelled else { return .ended }
                onMessage(message, same)
                continue
            }
            switch message {
            case .line(let seq, _, _, _, _, _): have?.lastSeq = seq
            case .synced(let seq): if let last = have?.lastSeq, seq > last { have?.lastSeq = seq }
            default: break
            }
            onMessage(message, same)
        }
        return .ended
    }
}
