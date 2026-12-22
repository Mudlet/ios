import CDataChannel
import Foundation
import MudletCore
import Synchronization
import Testing

@testable import MudletRtc

/// The PC's end in the test's own process, which runs on an iPhone too: it checks the offer's proof, and answers with a
/// connection of its own, whose channel gives back each text it is sent.
final class LoopbackPC: RemoteIntroducer {
    let pairing: RemotePairing
    private let connection: Int32
    private let answerFingerprint: String?
    private let changed: @Sendable (String) -> String

    /// `claiming` a fingerprint, the answer names that one in place of its own certificate's; it is sent as `changed`
    /// leaves it.
    init(
        claiming fingerprint: String? = nil, server: String = "wss://intro.example.org/ws", id: String = String(repeating: "B", count: 22),
        changed: @escaping @Sendable (String) -> String = { $0 }
    ) throws {
        self.changed = changed
        var config = rtcConfiguration()
        // Its certificate, and so the pairing, are needed before the offer
        config.disableAutoNegotiation = true
        connection = rtcCreatePeerConnection(&config)
        var offer = [CChar](repeating: 0, count: 65536)
        try #require(rtcCreateOffer(connection, &offer, Int32(offer.count)) > 0)
        let own = try #require(RemoteSDP.fingerprint(text(offer)))
        answerFingerprint = fingerprint
        let key = String(repeating: "A", count: 43)
        pairing = try #require(RemotePairing(
            json: #"{"s":"\#(server)","id":"\#(id)","fp":"\#(fingerprint ?? own)","k":"\#(key)"}"#))
        rtcSetDataChannelCallback(connection) { connection, channel, _ in
            LoopbackPC.opened.withLock { $0[connection] = channel }
            rtcSetMessageCallback(channel) { channel, bytes, size, _ in rtcSendMessage(channel, bytes, size) }
        }
    }

    deinit { rtcDeletePeerConnection(connection) }

    /// Whether the phone's channel has opened here.
    var wasOpened: Bool { Self.opened.withLock { $0[connection] != nil } }
    private static let opened = Mutex<[Int32: Int32]>([:])

    /// Ends the phone's channel alone, as a PC that refuses a `hello` does.
    func closeChannel() { Self.opened.withLock { _ = $0[connection].map(rtcClose) } }

    /// Ends the connection from this end.
    func drop() { rtcClosePeerConnection(connection) }

    func answer(to offer: String, mac: String, from pairing: RemotePairing) async throws -> String {
        guard let phone = RemoteSDP.fingerprint(offer), mac == self.pairing.proof(of: phone) else { throw RemoteFailure.notPaired }
        guard rtcSetRemoteDescription(connection, offer, "offer") >= 0, rtcSetLocalDescription(connection, "answer") >= 0 else {
            throw RemoteFailure.failed("the loopback PC took no offer")
        }
        // With no STUN server, it has this machine's addresses at once
        try await Task.sleep(for: .milliseconds(300))
        var answer = [CChar](repeating: 0, count: 65536)
        guard rtcGetLocalDescription(connection, &answer, Int32(answer.count)) > 0 else { throw RemoteFailure.failed("no answer") }
        let sdp = text(answer)
        guard let answerFingerprint, let own = RemoteSDP.fingerprint(sdp) else { return changed(sdp) }
        return changed(sdp.replacingOccurrences(of: own, with: answerFingerprint))
    }

    #if !canImport(Darwin)
        /// Waits at the introducing server, as Mudlet does, until the task given back is cancelled.
        func register() async throws -> Task<Void, any Error> {
            struct Message: Codable {
                var t: String
                var id, sid, sdp, mac, reason: String?
            }
            func json(_ message: Message) throws -> String { String(decoding: try JSONEncoder().encode(message), as: UTF8.self) }
            let socket = try RtcSocket(pairing.server)
            try await socket.send(try json(Message(t: "register", id: pairing.id)))
            let registered = try await socket.receive()
            #expect(registered == #"{"t":"registered"}"#)
            return Task {
                defer { socket.close() }
                while true {
                    let offer = try JSONDecoder().decode(Message.self, from: Data(try await socket.receive().utf8))
                    guard offer.t == "offer", let sdp = offer.sdp, let mac = offer.mac else { continue }
                    do {
                        let answer = try await answer(to: sdp, mac: mac, from: pairing)
                        try await socket.send(try json(Message(t: "answer", sid: offer.sid, sdp: answer)))
                    } catch RemoteFailure.notPaired {
                        try await socket.send(try json(Message(t: "reject", sid: offer.sid, reason: "not-paired")))
                    }
                }
            }
        }
    #endif
}

private func text(_ buffer: [CChar]) -> String {
    String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
}
