import MudletCore
@testable import MudletRtc
import Synchronization
import Testing

/// The way in over libdatachannel at both ends, the other in this process: on an iPhone too, where there is no fake PC.
@Suite(.timeLimit(.minutes(1)))
struct IntroducedWayInTests {
    private func wayIn(_ pairing: RemotePairing, _ introducer: any RemoteIntroducer, open: Duration = .seconds(20)) -> IntroducedWayIn {
        var timing = IntroducedWayIn.Timing()
        timing.open = open
        return IntroducedWayIn(pairing: pairing, introducer: introducer, stunServers: [], timing: timing)
    }

    @Test func textGoesBothWaysOnTheChannel() async throws {
        let pc = try LoopbackPC()
        let channel = try await wayIn(pc.pairing, pc).open()
        defer { channel.close() }
        let long = String(repeating: "x", count: 100_000)
        for said in ["say 🐉 Grüße", "", long] {
            #expect(channel.send(said))
        }
        var heard = channel.messages.makeAsyncIterator()
        #expect(await heard.next() == "say 🐉 Grüße")
        #expect(await heard.next() == "")
        #expect(await heard.next() == long)
    }

    @Test func theMessagesEndWhenThePCGoes() async throws {
        let pc = try LoopbackPC()
        let channel = try await wayIn(pc.pairing, pc).open()
        defer { channel.close() }
        pc.drop()
        for await _ in channel.messages {}
        #expect(!channel.send("too late"))
    }

    @Test func theMessagesEndWhenThePCClosesTheChannelAlone() async throws {
        let pc = try LoopbackPC()
        let channel = try await wayIn(pc.pairing, pc).open()
        defer { channel.close() }
        // The PC's end has it once something has come on it
        #expect(channel.send("hello"))
        for await _ in channel.messages { break }
        pc.closeChannel()
        for await _ in channel.messages {}
    }

    // libdatachannel tells of the end while its channel still takes what is sent
    @Test func nothingIsSentOnceTheEndIsTold() async throws {
        let pc = try LoopbackPC()
        let peer = try #require(try await wayIn(pc.pairing, pc).open() as? RtcPeer)
        defer { peer.close() }
        peer.ended()
        #expect(!peer.send("too late"))
    }

    @Test func aClosedChannelEndsItsMessagesAndSendsNothing() async throws {
        let pc = try LoopbackPC()
        let channel = try await wayIn(pc.pairing, pc).open()
        channel.close()
        channel.close()
        for await _ in channel.messages {}
        #expect(!channel.send("too late"))
    }

    @Test func anAnswerOfAnotherCertificateIsRefused() async throws {
        let (pc, other) = (try LoopbackPC(), try LoopbackPC())
        // The other answers this device's offer, whose proof both take, as the two share the secret
        await #expect(throws: RemoteFailure.wrongPC) { try await wayIn(pc.pairing, other).open() }
    }

    @Test func aPCThatOnlyClaimsThePairedCertificateIsNotConnectedTo() async throws {
        let pc = try LoopbackPC(claiming: Array(repeating: "AB", count: 32).joined(separator: ":"))
        await #expect(throws: RemoteFailure.failed("the PC was reached, but gave no channel, or not with its certificate")) {
            try await wayIn(pc.pairing, pc, open: .seconds(10)).open()
        }
        #expect(!pc.wasOpened)
    }

    @Test func whatTheIntroducerThrowsIsWhatOpeningThrows() async throws {
        let pc = try LoopbackPC()
        let stranger = try #require(RemotePairing(json: pc.pairing.json.replacingOccurrences(of: "AAAA", with: "BBBB")))
        await #expect(throws: RemoteFailure.notPaired) { try await wayIn(stranger, pc).open() }
    }

    @Test func aPCThatNeverAnswersIsGivenUp() async throws {
        let pc = try LoopbackPC()
        await #expect(throws: RemoteFailure.noAnswer) { try await wayIn(pc.pairing, Silent(), open: .milliseconds(200)).open() }
    }

    @Test func cancellingEndsTheWaitForAnAnswer() async throws {
        let pc = try LoopbackPC()
        let silent = Silent()
        let opening = Task { [wayIn = wayIn(pc.pairing, silent)] in try await wayIn.open() }
        for await _ in silent.asked { break }
        opening.cancel()
        await #expect(throws: (any Error).self) { try await opening.value }
    }

    // Not timed: a busy simulator has stood still for 8 s. libdatachannel marks the end of an offer's addresses once every
    // server has answered or been given up, which takes it over 20 s here
    @Test func theOfferGoesWithoutASTUNServersAnswer() async throws {
        // Of this machine's, a port nothing answers on; with no server to wait for, the offer has the mark
        for (servers, marked) in [(["stun:127.0.0.1:9"], false), ([], true)] {
            let pc = try LoopbackPC()
            var timing = IntroducedWayIn.Timing()
            timing.gather = .milliseconds(300)
            let introducer = Noting(pc)
            let wayIn = IntroducedWayIn(pairing: pc.pairing, introducer: introducer, stunServers: servers, timing: timing)
            try await wayIn.open().close()
            #expect(introducer.offer.withLock { $0 }?.contains("a=end-of-candidates") == marked)
        }
    }
}

/// Introduces the PC, and keeps the offer it gave it
private final class Noting: RemoteIntroducer {
    let offer = Mutex<String?>(nil)
    private let pc: LoopbackPC

    init(_ pc: LoopbackPC) { self.pc = pc }

    func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String {
        self.offer.withLock { $0 = offer }
        return try await pc.answer(to: offer, mac: mac, from: pairing)
    }
}

/// An introducer that takes the offer and says nothing
private final class Silent: RemoteIntroducer {
    let asked: AsyncStream<Void>
    private let ask: AsyncStream<Void>.Continuation

    init() { (asked, ask) = AsyncStream.makeStream() }

    func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String {
        ask.yield()
        try await Task.sleep(for: .seconds(3600))
        return ""
    }
}
