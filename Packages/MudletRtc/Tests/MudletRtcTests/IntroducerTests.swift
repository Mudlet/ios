import Foundation
import MudletCore
import Synchronization
import Testing

@testable import MudletRtc

/// What the introducing server says, whatever it says, and the server itself where one runs.
@Suite(.timeLimit(.minutes(1)))
struct IntroducerTests {
    /// A server that says each of these to whatever it is sent, and then ends
    private final class Said: TextSocket {
        private let texts: Mutex<[String]>
        let sent = Mutex<[String]>([])
        let closed = Atomic(false)

        init(_ texts: [String]) { self.texts = Mutex(texts) }

        func send(_ text: String) async throws { sent.withLock { $0.append(text) } }
        func receive() async throws -> String {
            guard let text = texts.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { throw URLError(.networkConnectionLost) }
            return text
        }
        func close() { closed.store(true, ordering: .relaxed) }
    }

    private func answer(_ texts: String...) async throws -> (String, Said) {
        let socket = Said(texts)
        let pairing = try LoopbackPC().pairing
        defer {
            let closed = socket.closed.load(ordering: .relaxed)
            #expect(closed)
        }
        return (try await WebSocketIntroducer { _ in socket }.answer(to: "v=0\r\n", mac: "ab", from: pairing), socket)
    }

    @Test func theOfferGoesWithItsProofAndTheAnswerComesBack() async throws {
        let (sdp, socket) = try await answer(#"{"t":"answer","sdp":"v=0\r\na=x"}"#)
        #expect(sdp == "v=0\r\na=x")
        let sent = try #require(try JSONSerialization.jsonObject(with: Data(socket.sent.withLock { $0[0] }.utf8)) as? [String: String])
        #expect(sent == ["t": "offer", "id": String(repeating: "B", count: 22), "sdp": "v=0\r\n", "mac": "ab"])
    }

    @Test func whatIsNoReplyIsLeft() async throws {
        let (sdp, _) = try await answer("", "[1]", "{", #"{"t":7}"#, #"{"t":"pong"}"#, #"{"sdp":"x"}"#, #"{"t":"answer","sdp":"y"}"#)
        #expect(sdp == "y")
    }

    @Test(arguments: [
        (#"{"t":"error","reason":"pc-offline"}"#, RemoteFailure.noAnswer), (#"{"t":"error","reason":"not-paired"}"#, .notPaired),
        (#"{"t":"error","reason":"pc-error"}"#, .failed("the PC refused: pc-error")), (#"{"t":"error"}"#, .failed("the PC refused: no reason")),
    ])
    func aRefusalSaysWhich(_ text: String, _ failure: RemoteFailure) async {
        await #expect(throws: failure) { try await answer(text) }
    }

    @Test func aServerThatEndsWithoutAReplyWasNotReached() async throws {
        let failure = await #expect(throws: RemoteFailure.self) { try await answer(#"{"t":"pong"}"#) }
        guard case .noServer = failure else {
            Issue.record("\(String(describing: failure))")
            return
        }
    }

    /// A server that takes the connection and never opens the socket, or, `opens`, never says a word: only closing it
    /// ends a wait, as cancelling URLSession's does not
    private final class Stuck: TextSocket {
        private let opens: Bool
        private let (ending, end) = AsyncStream.makeStream(of: Void.self)
        let (waits, waiting) = AsyncStream.makeStream(of: Void.self)

        init(opens: Bool) { self.opens = opens }

        func send(_ text: String) async throws { if !opens { try await wait() } }
        func receive() async throws -> String {
            try await wait()
            return ""
        }
        func close() { end.finish() }

        private func wait() async throws {
            waiting.yield()
            // In a task that is not cancelled with this one
            await Task.detached { [ending] in for await _ in ending {} }.value
            throw URLError(.cancelled)
        }
    }

    @Test func aServerThatNeverOpensTheSocketWasNotReached() async throws {
        let pc = try LoopbackPC()
        let introducer = WebSocketIntroducer(opening: .milliseconds(100)) { _ in Stuck(opens: false) }
        let failure = await #expect(throws: RemoteFailure.self) {
            try await IntroducedWayIn(pairing: pc.pairing, introducer: introducer, stunServers: []).open()
        }
        guard case .noServer = failure else {
            Issue.record("\(String(describing: failure))")
            return
        }
    }

    @Test func aPCThatIsLongInAnsweringIsNotTheServersFailure() async throws {
        let pc = try LoopbackPC()
        let introducer = WebSocketIntroducer(opening: .milliseconds(100)) { _ in Stuck(opens: true) }
        var timing = IntroducedWayIn.Timing()
        timing.open = .milliseconds(600)
        await #expect(throws: RemoteFailure.noAnswer) {
            try await IntroducedWayIn(pairing: pc.pairing, introducer: introducer, stunServers: [], timing: timing).open()
        }
    }

    @Test(arguments: [false, true]) func cancellingEndsWhateverTheServerIsWaitedFor(opens: Bool) async throws {
        let socket = Stuck(opens: opens)
        let pairing = try LoopbackPC().pairing
        let asking = Task { try await WebSocketIntroducer { _ in socket }.answer(to: "o", mac: "m", from: pairing) }
        for await _ in socket.waits { break }
        asking.cancel()
        await #expect(throws: CancellationError.self) { try await asking.value }
    }

    // A port of this machine that nothing listens on
    @Test func aServerThatIsNotThereWasNotReached() async throws {
        let pairing = try LoopbackPC(server: "ws://127.0.0.1:1/ws").pairing
        let failure = await #expect(throws: RemoteFailure.self) {
            try await WebSocketIntroducer.forTests.answer(to: "v=0\r\n", mac: "", from: pairing)
        }
        guard case .noServer = failure else {
            Issue.record("\(String(describing: failure))")
            return
        }
    }

    private func opening(_ from: String, _ to: String, within time: Duration) async throws {
        let pc = try LoopbackPC { answer in
            #expect(answer.contains(from))
            return answer.replacingOccurrences(of: from, with: to)
        }
        var timing = IntroducedWayIn.Timing()
        timing.open = time
        try await IntroducedWayIn(pairing: pc.pairing, introducer: pc, stunServers: [], timing: timing).open().close()
    }

    // Each passes the check of the fingerprint, which comes first
    @Test(arguments: [
        ("a=ice-pwd:", "a=was-ice-pwd:"), ("a=setup:active", "a=setup:actpass"), ("a=candidate:", "a=candidate:\u{0}😀 1 UDP x y z"),
        ("a=max-message-size:", "a=max-message-size:-99999999999999999999"),
    ])
    func anAnswerThatCannotBeUsedFailsAtOnce(_ from: String, _ to: String) async {
        await #expect(throws: RemoteFailure.failed("the PC's answer could not be used")) {
            try await opening(from, to, within: .seconds(30))
        }
    }

    // libdatachannel takes these, and nothing comes of them but a failed attempt
    @Test(arguments: [
        ("a=ice-ufrag:", "a=ice-ufrag:!"), ("a=ice-ufrag:", "a=ice-ufrag:" + String(repeating: "a", count: 300)),
        ("a=sctp-port:", "a=sctp-port:99999999999"),
    ])
    func anAnswerOfRubbishIsAFailedAttempt(_ from: String, _ to: String) async {
        await #expect(throws: RemoteFailure.self) { try await opening(from, to, within: .seconds(2)) }
    }

    @Test func theDefaultsAreMudlets() throws {
        let pc = try LoopbackPC()
        let wayIn = IntroducedWayIn(pairing: pc.pairing, introducer: pc)
        #expect(wayIn.stunServers == ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"])
        #expect(wayIn.timing.gather == .seconds(5))
        #expect(wayIn.timing.open == .seconds(30))
    }

    #if !canImport(Darwin)
    /// Mudlet/remote-play-introducer itself, where Scripts/start-introducer.sh has started it (Linux's CI job)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MUDLET_INTRODUCER"] != nil))
    func theServerItselfIntroducesTheTwo() async throws {
        let server = try #require(ProcessInfo.processInfo.environment["MUDLET_INTRODUCER"])
        // Of its own: the server knows a PC by it
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let pc = try LoopbackPC(server: server, id: id)
        let wayIn = IntroducedWayIn(pairing: pc.pairing, introducer: WebSocketIntroducer.forTests, stunServers: [])
        await #expect(throws: RemoteFailure.noAnswer) { try await wayIn.open() }

        let registered = try await pc.register()
        defer { registered.cancel() }
        let stranger = try #require(RemotePairing(json: pc.pairing.json.replacingOccurrences(of: "AAAA", with: "BBBB")))
        await #expect(throws: RemoteFailure.notPaired) {
            try await IntroducedWayIn(pairing: stranger, introducer: WebSocketIntroducer.forTests, stunServers: []).open()
        }
        let channel = try await wayIn.open()
        defer { channel.close() }
        #expect(channel.send("say 🐉 Grüße"))
        for await heard in channel.messages {
            #expect(heard == "say 🐉 Grüße")
            break
        }
    }
    #endif
}
