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
    enum Hang { case untilCancelled, untilLetGo }

    let attempts: AsyncStream<FakePCChannel>
    private let told: AsyncStream<FakePCChannel>.Continuation
    private let failures: Mutex<[RemoteFailure]>
    private let hang: Mutex<Hang?>
    private let letGo = AsyncStream.makeStream(of: Void.self)
    let cancelled = Atomic(false)

    /// Fails with each of `failures` first. With `hang`, the first attempt opens its channel only once let go, though
    /// its task was cancelled meanwhile, or never, ending with its task
    init(failures: [RemoteFailure] = [], hang: Hang? = nil) {
        self.failures = Mutex(failures)
        self.hang = Mutex(hang)
        (attempts, told) = AsyncStream.makeStream(of: FakePCChannel.self)
    }

    func open() async throws -> any RemoteChannel {
        let channel = FakePCChannel()
        if let failure = failures.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw failure }
        told.yield(channel)
        switch hang.withLock({ hang in
            defer { hang = nil }
            return hang
        }) {
        case nil: break
        case .untilCancelled:
            do {
                try await Task.sleep(for: .seconds(3600))
            } catch {
                cancelled.store(true, ordering: .relaxed)
                throw error
            }
        case .untilLetGo:
            // In a task of its own, which the link's cancelling does not reach
            let stream = letGo.stream
            await Task.detached { for await _ in stream { break } }.value
        }
        return channel
    }

    func failNext(with failure: RemoteFailure) { failures.withLock { $0.append(failure) } }

    func release() { letGo.continuation.yield() }

    /// How many attempts nobody has taken
    func rest() async -> Int {
        told.finish()
        return await attempts.reduce(0) { count, _ in count + 1 }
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
        timing.retry = { _ in .milliseconds(1) }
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
        // The phone's network goes, as when it leaves its Wi-Fi, with lines 4 and 5 still on their way: Mudlet says synced
        // even where a slow channel has it send the last of a long scrollback later
        first.close()

        let again = try await wayIn.next()
        #expect(try await again.heard() == ["t": "hello", "v": 54, "client": "ios", "instance": "pc-1", "lastSeq": 3])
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

    /// The app may stop or start it for any state it is told of
    @Test func aStopAsItStartsHolds() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        link.onState = { [weak link] _ in link?.stop() }
        link.start()
        #expect(link.state == .stopped)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await wayIn.rest() == 0, "nothing is opened")
    }

    @Test func aStartAsItStartsLeavesOneRun() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        link.onState = { [weak link] _ in
            link?.onState = { _ in }
            link?.stop()
            link?.start()
        }
        link.start()
        let channel = try await wayIn.next()
        _ = try await channel.heard()
        try await Task.sleep(for: .milliseconds(50))
        link.stop()
        #expect(!channel.isOpen)
        #expect(await wayIn.rest() == 0)
    }

    /// Else the PC's new lines take old ones' numbers
    @Test func aNewRunOfThePCIsToldThoughTheLinkWasStoppedAsItAttached() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        let first = Told(link)
        link.start()
        let pc = try await wayIn.next()
        pc.hello()
        pc.line(1)
        _ = await first.message { if case .line = $0 { true } else { false } }
        link.onState = { [weak link] in if $0 == .attached { link?.stop() } }
        pc.close()
        try await wayIn.next().hello("pc-2")
        while link.state != .stopped { try await Task.sleep(for: .milliseconds(1)) }
        let told = Told(link)
        link.start()
        defer { link.stop() }
        try await wayIn.next().hello("pc-2")
        #expect(await told.message { _ in true }?.1 == false)
    }

    @Test(arguments: [false, true])
    func aRetryIsTheNewStartsThoughAnEarlierOneWaited(inCallback: Bool) async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer, .wrongPC])
        var timing = quick()
        timing.retry = { _ in .seconds(3600) }
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        @MainActor func again() {
            link.onState = { _ in }
            link.stop()
            link.start()
            link.retry()
        }
        let told = Told(link)
        if inCallback { link.onState = { if $0 == .connecting(after: .noAnswer) { again() } } }
        link.start()
        defer { link.stop() }
        if !inCallback {
            #expect(await told.failure() == .noAnswer)
            try await Task.sleep(for: .milliseconds(20))
            again()
        }
        _ = try await wayIn.next()
    }

    @Test func aStopEndsAnAttemptUnderWay() async throws {
        let wayIn = FakeWayIn(hang: .untilCancelled)
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        link.start()
        _ = try await wayIn.next()
        var told: [RemoteLink.State] = []
        link.onState = { told.append($0) }
        link.stop()
        while !wayIn.cancelled.load(ordering: .relaxed) { try await Task.sleep(for: .milliseconds(1)) }
        try await Task.sleep(for: .milliseconds(20))
        #expect(told == [])
    }

    /// The PC gives its one place to the newest channel: one left open would take it from the link started since
    @Test func aChannelThatOpensAfterAStopIsClosedUnused() async throws {
        let wayIn = FakeWayIn(hang: .untilLetGo)
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        link.start()
        let late = try await wayIn.next()
        link.stop()
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let second = try await wayIn.next()
        second.hello()
        _ = await told.message { _ in true }
        wayIn.release()
        while late.isOpen { try await Task.sleep(for: .milliseconds(1)) }
        #expect(await late.rest() == [])
        #expect(link.send(.send("look")))
    }

    @Test func aStopFromAMessageIsTheLastThingTold() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        var told: [RemoteMessage] = []
        link.onMessage = { [weak link] message, _ in
            told.append(message)
            if told.count == 2 { link?.stop() }
        }
        link.start()
        let channel = try await wayIn.next()
        channel.hello()
        for seq in 1...5 { channel.line(seq) }
        while link.state != .stopped { try await Task.sleep(for: .milliseconds(1)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(told.count == 2)
    }

    /// A first attach can bring a hundred thousand lines: the screen is drawn, and the link can be stopped, meanwhile
    @Test func aLongScrollbackLeavesTheMainActorTurns() async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick())
        var told = 0
        link.onMessage = { [weak link] _, _ in
            told += 1
            // As lines take longer to show than to read, so that the next ones are always there
            usleep(1000)
            if told == 1 { Task { link?.stop() } }
        }
        link.start()
        let channel = try await wayIn.next()
        channel.hello()
        for seq in 1...600 { channel.line(seq) }
        while link.state != .stopped { try await Task.sleep(for: .milliseconds(1)) }
        #expect(told < 300, "\(told) of 601 messages before another turn")
    }

    // Which attempt each wait was asked for
    private final class Waits: Sendable {
        private let asked = Mutex<[Int]>([])
        var all: [Int] { asked.withLock { $0 } }
        func timing(_ timing: RemoteLink.Timing, wait: Duration = .milliseconds(1)) -> RemoteLink.Timing {
            var timing = timing
            timing.retry = { attempt in
                self.asked.withLock { $0.append(attempt) }
                return wait
            }
            return timing
        }
    }

    /// Two phones at one PC take its one place from each other; a PC of another version refuses each hello
    @Test func aChannelThatSoonEndsIsAFailedAttempt() async throws {
        let wayIn = FakeWayIn()
        let waits = Waits()
        let link = RemoteLink(wayIn: wayIn, timing: waits.timing(quick()))
        let told = Told(link)
        link.start()
        defer { link.stop() }
        for _ in 1...3 {
            let channel = try await wayIn.next()
            _ = try await channel.heard()
            channel.hello()
            channel.close()
            #expect(await told.failure() == .ended)
        }
        _ = try await wayIn.next()
        #expect(waits.all == [1, 2, 3])
    }

    @Test func theWaitsStartShortAgainAfterARetry() async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer, .wrongPC, .notPaired])
        let waits = Waits()
        let link = RemoteLink(wayIn: wayIn, timing: waits.timing(quick(), wait: .seconds(3600)))
        let told = Told(link)
        link.start()
        defer { link.stop() }
        for failure in [RemoteFailure.noAnswer, .wrongPC, .notPaired] {
            #expect(await told.failure() == failure)
            link.retry()
        }
        _ = try await wayIn.next()
        #expect(waits.all == [1, 1, 1])
    }

    @Test func theWaitsStartShortAgainAfterAChannelThatHadSettled() async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer, .noAnswer])
        let waits = Waits()
        let link = RemoteLink(wayIn: wayIn, timing: waits.timing(quick(settled: .zero)))
        link.start()
        defer { link.stop() }
        let settled = try await wayIn.next()
        wayIn.failNext(with: .noAnswer)
        settled.close()
        _ = try await wayIn.next()
        #expect(waits.all == [1, 2, 1])
    }

    /// Else two phones at one PC, one tapped once, would no longer wait for each other
    @Test func aRetryIsSpentOnceTheAttemptUnderWayAttaches() async throws {
        let wayIn = FakeWayIn(hang: .untilLetGo)
        var timing = quick()
        timing.retry = { _ in .seconds(3600) }
        let link = RemoteLink(wayIn: wayIn, timing: timing)
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let channel = try await wayIn.next()
        link.retry()
        wayIn.release()
        channel.hello()
        _ = await told.message { _ in true }
        channel.close()
        #expect(await told.failure() == .ended)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await wayIn.rest() == 0, "the next attempt waits")
    }

    @Test func aChannelThatHadSettledIsOpenedAgainAtOnce() async throws {
        let wayIn = FakeWayIn()
        var timing = quick(settled: .zero)
        timing.retry = { _ in .seconds(3600) }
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

    /// Settled or not: two phones that each took the place back would never let one another play
    @Test(arguments: [(Duration.zero, true), (.seconds(60), true), (.seconds(60), false)])
    func anotherPhoneInItsPlaceIsLeftThereUntilThePlayerAsks(settled: Duration, greeted: Bool) async throws {
        let wayIn = FakeWayIn()
        let link = RemoteLink(wayIn: wayIn, timing: quick(settled: settled))
        let told = Told(link)
        link.start()
        defer { link.stop() }
        let channel = try await wayIn.next()
        if greeted { channel.hello() }
        channel.say(#"{"t":"error","message":"another phone took over","reason":"replaced"}"#)
        #expect(await told.failure() == .replaced)
        // Fifty times the wait after any other failure
        try await Task.sleep(for: .milliseconds(50))
        #expect(link.state == .connecting(after: .replaced))
        #expect(!channel.isOpen)
        link.retry()
        try await wayIn.next().hello()
        #expect(await told.state { $0 == .attached } == .attached)
    }

    @Test func aRetryEndsTheWait() async throws {
        let wayIn = FakeWayIn(failures: [.noAnswer, .noAnswer])
        var timing = quick()
        timing.retry = { _ in .seconds(3600) }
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
        timing.retry = { _ in .seconds(3600) }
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
        #expect(await channel.rest().count >= 1, "given up at the third silence, not the second")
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
        let waits = [0, 1, 2, 3, 5, 6, 10, .max].map(RemoteLink.Timing().retry)
        #expect(waits == [1, 1, 2, 4, 16, 30, 30, 30].map { .seconds($0) })
    }
}
