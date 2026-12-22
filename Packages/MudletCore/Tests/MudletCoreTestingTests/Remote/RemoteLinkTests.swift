import Foundation
import MudletCore
import Synchronization
import Testing

/// The test's end of a channel, as the PC has it
final class FakePCChannel: RemoteChannel {
    let messages: AsyncStream<String>
    private let toPhone: AsyncStream<String>.Continuation
    private let fromPhone = AsyncStream.makeStream(of: String.self)
    private let open = Mutex(true)

    init() { (messages, toPhone) = AsyncStream.makeStream(of: String.self) }

    var isOpen: Bool { open.withLock { $0 } }

    func send(_ text: String) -> Bool {
        guard isOpen else { return false }
        fromPhone.continuation.yield(text)
        return true
    }

    func close() {
        open.withLock { $0 = false }
        toPhone.finish()
    }

    func say(_ json: String) { toPhone.yield(json) }

    func hello(_ instance: String = "pc-1") { say(#"{"t":"hello","v":54,"pid":7,"instance":"\#(instance)"}"#) }

    func line(_ seq: Int, _ text: String? = nil) {
        say(#"{"t":"line","seq":\#(seq),"text":"\#(text ?? "line \(seq)")","runs":[],"prompt":false,"time":0}"#)
    }

    /// All it was sent and not heard, once it is closed
    func rest() async -> [String] {
        fromPhone.continuation.finish()
        var rest: [String] = []
        for await text in fromPhone.stream { rest.append(text) }
        return rest
    }

    /// The next request that is no ping, or with `pings` that is one
    func heard(pings: Bool = false) async throws -> NSDictionary {
        for await text in fromPhone.stream {
            let request = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
            if (request["t"] as? String == "ping") == pings { return request }
        }
        throw RemoteFailure.ended
    }
}

/// Opens what the test gives it, each attempt told in `attempts`
final class FakeWayIn: RemoteWayIn {
    let attempts: AsyncStream<FakePCChannel>
    private let told: AsyncStream<FakePCChannel>.Continuation
    private let failures: Mutex<[RemoteFailure]>
    private let hangs: Bool

    /// Fails with each of `failures` first; with `hangs`, opens nothing until its task is cancelled
    init(failures: [RemoteFailure] = [], hangs: Bool = false) {
        self.failures = Mutex(failures)
        self.hangs = hangs
        (attempts, told) = AsyncStream.makeStream(of: FakePCChannel.self)
    }

    func open() async throws -> any RemoteChannel {
        let channel = FakePCChannel()
        if let failure = failures.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw failure }
        told.yield(channel)
        if hangs { try await Task.sleep(for: .seconds(3600)) }
        return channel
    }

    func next() async throws -> FakePCChannel {
        for await channel in attempts { return channel }
        throw RemoteFailure.ended
    }
}

// Android's RemoteLinkTest and EngineLink's tests, of what happens once a way in is there
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RemoteLinkTests {
    private func quick(settled: Duration = .seconds(60)) -> RemoteLink.Timing {
        var timing = RemoteLink.Timing()
        timing.ping = .seconds(30)
        timing.settled = settled
        timing.firstRetry = .milliseconds(1)
        timing.longestRetry = .milliseconds(1)
        return timing
    }

    /// What a link tells, for a test to wait for
    @MainActor private final class Told {
        let messages: AsyncStream<(RemoteMessage, Bool)>
        let states: AsyncStream<RemoteLink.State>

        init(_ link: RemoteLink) {
            let (messages, message) = AsyncStream.makeStream(of: (RemoteMessage, Bool).self)
            let (states, state) = AsyncStream.makeStream(of: RemoteLink.State.self)
            self.messages = messages
            self.states = states
            link.onMessage = { message.yield(($0, $1)) }
            link.onState = { state.yield($0) }
        }

        func message(where fits: (RemoteMessage) -> Bool) async -> (RemoteMessage, Bool)? {
            for await told in messages where fits(told.0) { return told }
            return nil
        }

        func state(where fits: (RemoteLink.State) -> Bool) async -> RemoteLink.State? {
            for await state in states where fits(state) { return state }
            return nil
        }

        func failure() async -> RemoteFailure? {
            for await state in states { if case .connecting(let failure?) = state { return failure } }
            return nil
        }
    }

    @Test func aLinkThatReconnectsPicksUpAfterTheLastLineItHas() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let first = try await wayIn.next()
        #expect(try await first.heard() == ["t": "hello", "v": 54, "client": "ios"])
        #expect(!link.send(.send("too soon")), "nothing goes before the PC's hello")
        first.hello()
        #expect(await told.message { _ in true }?.1 == false)
        #expect(link.state == .attached)
        for seq in 1...3 { first.line(seq) }
        first.say(#"{"t":"synced","seq":5}"#)
        _ = await told.message { $0 == .synced(seq: 5) }
        // The phone's network goes, as when it leaves its Wi-Fi
        first.close()

        let again = try await wayIn.next()
        #expect(try await again.heard() == ["t": "hello", "v": 54, "client": "ios", "instance": "pc-1", "lastSeq": 5])
        again.hello()
        #expect(await told.message { _ in true }?.1 == true)
        #expect(link.send(.send("look")))
        #expect(try await again.heard() == ["t": "send", "text": "look"])
        again.line(6)
        _ = await told.message { if case .line = $0 { true } else { false } }
        again.close()

        // Mudlet was started again there: its lines count from 1
        let restarted = try await wayIn.next()
        #expect(try await restarted.heard()["lastSeq"] as? Int == 6)
        restarted.hello("pc-2")
        #expect(await told.message { _ in true }?.1 == false)
        restarted.line(1)
        _ = await told.message { if case .line = $0 { true } else { false } }
        restarted.close()
        let last = try await wayIn.next().heard()
        #expect(last["instance"] as? String == "pc-2")
        #expect(last["lastSeq"] as? Int == 1)
    }

    @Test func aStoppedLinkPicksUpWhereItWasOnceStartedAgain() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        let told = Told(link)
        link.start()
        let first = try await wayIn.next()
        first.hello()
        first.line(1)
        _ = await told.message { if case .line = $0 { true } else { false } }
        var after: [String] = []
        link.onState = { after.append("\($0)") }
        link.onMessage = { message, _ in after.append("\(message)") }
        first.line(2)
        link.stop()
        #expect(link.state == .stopped)
        #expect(!first.isOpen)
        #expect(!link.send(.send("look")))
        try await Task.sleep(for: .milliseconds(50))
        #expect(after == [], "a stopped link tells nothing")
        link.start()
        defer { link.stop() }
        #expect(try await wayIn.next().heard()["lastSeq"] as? Int == 1, "the line not told is asked for again")
    }

    @Test func aStopEndsAnAttemptUnderWay() async throws {
        let wayIn = FakeWayIn(hangs: true)
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        link.start()
        _ = try await wayIn.next()
        var told: [RemoteLink.State] = []
        link.onState = { told.append($0) }
        link.stop()
        try await Task.sleep(for: .milliseconds(50))
        #expect(told == [])
    }

    /// Two phones at one PC take its one place from each other; a PC of another version refuses each hello
    @Test func aChannelThatSoonEndsIsAFailedAttempt() async throws {
        let wayIn = FakeWayIn()
        var timing = quick()
        timing.firstRetry = .milliseconds(20)
        timing.longestRetry = .seconds(30)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        let told = Told(link)
        link.start()
        defer { link.stop() }
        var began: [ContinuousClock.Instant] = []
        for _ in 1...4 {
            let channel = try await wayIn.next()
            began.append(.now)
            _ = try await channel.heard()
            channel.hello()
            channel.close()
            #expect(await told.failure() == .ended)
        }
        // At least 20, 40 and 80 ms, however busy the machine
        #expect(began[0].duration(to: began[1]) >= .milliseconds(20))
        #expect(began[1].duration(to: began[2]) >= .milliseconds(40))
        #expect(began[2].duration(to: began[3]) >= .milliseconds(80))
    }

    @Test func aChannelThatHadSettledIsOpenedAgainAtOnce() async throws {
        let wayIn = FakeWayIn()
        var timing = quick(settled: .zero)
        timing.firstRetry = .seconds(3600)
        timing.longestRetry = .seconds(3600)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        link.start()
        defer { link.stop() }
        let first = try await wayIn.next()
        first.hello()
        first.close()
        _ = try await wayIn.next()
        #expect(link.state == .connecting(after: nil))
    }

    @Test func whyThePCIsNotReachedIsTold() async throws {
        let failures: [RemoteFailure] = [.noAnswer, .wrongPC, .notPaired, .failed("x")]
        let wayIn = FakeWayIn(failures: failures)
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        let told = Told(link)
        link.start()
        defer { link.stop() }
        for failure in failures { #expect(await told.failure() == failure) }
        let other = try await wayIn.next()
        other.say(#"{"t":"error","message":"expected hello with v=55"}"#)
        #expect(await told.failure() == .otherVersion)
        let odd = try await wayIn.next()
        odd.line(1, "hunter2")
        #expect(await told.failure() == .failed("the PC answered the hello with something else"))
        #expect(!odd.isOpen)
        let broken = try await wayIn.next()
        broken.hello()
        broken.say(#"{"t":"line","text":"hunter2"}"#)
        #expect(await told.failure() == .failed("a message from the PC could not be read"))
        #expect(!broken.isOpen)
    }

    @Test func aRetryEndsTheWait() async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer, .noAnswer])
        var timing = quick()
        timing.firstRetry = .seconds(3600)
        timing.longestRetry = .seconds(3600)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        let told = Told(link)
        link.start()
        defer { link.stop() }
        #expect(await told.failure() == .noAnswer)
        link.retry()
        #expect(link.state == .connecting(after: nil))
        #expect(await told.failure() == .noAnswer, "the same failure again is told again")
        link.retry()
        _ = try await wayIn.next()
    }

    /// As a tap on Try again the moment the failure shows
    @Test func aRetryBeforeTheWaitHasBegunCounts() async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer])
        var timing = quick()
        timing.firstRetry = .seconds(3600)
        timing.longestRetry = .seconds(3600)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        link.onState = { [weak link] in if $0 == .connecting(after: .noAnswer) { link?.retry() } }
        link.start()
        defer { link.stop() }
        _ = try await wayIn.next()
    }

    @Test func aPathThatGoesQuietEndsAndOneThatAnswersDoesNot() async throws {
        let wayIn = FakeWayIn()
        var timing = quick()
        timing.ping = .milliseconds(200)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let channel = try await wayIn.next()
        channel.hello()
        for _ in 1...4 {
            #expect(try await channel.heard(pings: true) == ["t": "ping", "id": 0])
            channel.say(#"{"t":"pong","id":0}"#)
        }
        // A Mudlet busy with a script answers late
        for _ in 1...2 { _ = try await channel.heard(pings: true) }
        #expect(channel.isOpen)
        channel.say(#"{"t":"pong","id":0}"#)
        for _ in 1...2 { _ = try await channel.heard(pings: true) }
        #expect(channel.isOpen)
        #expect(await told.failure() == .ended)
        #expect(!channel.isOpen)
    }

    @Test func aPCThatNeverSaysHelloIsGivenUpUnpinged() async throws {
        let wayIn = FakeWayIn()
        var timing = quick()
        timing.ping = .milliseconds(30)
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let channel = try await wayIn.next()
        #expect(try await channel.heard()["t"] as? String == "hello")
        #expect(await told.failure() == .ended)
        #expect(await channel.rest() == [], "Mudlet refuses a ping before its hello, and ends the channel")
    }

    @Test func theWaitsDoubleToHalfAMinute() {
        let timing = RemoteLink.Timing()
        #expect([-1, 0, 1, 2, 3, 5, 6, 10, .max].map(timing.retry(after:)) == [1, 1, 1, 2, 4, 16, 30, 30, 30].map { .seconds($0) })
    }
}
