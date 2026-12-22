import CDataChannel
import Foundation
import MudletCore
import MudletRtc
import Synchronization
import Testing

/// The PC's end in the test's own process, which runs on an iPhone too: it checks the offer's proof, and answers with a
/// connection of its own, whose channel gives back each text it is sent.
final class LoopbackPC: RemoteIntroducer {
    let pairing: RemotePairing
    private let connection: Int32
    private let answerFingerprint: String?

    /// `claiming` a fingerprint, the answer names that one in place of its own certificate's.
    init(claiming fingerprint: String? = nil) throws {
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
            json: #"{"s":"wss://intro.example.org/ws","id":"\#(String(repeating: "B", count: 22))","fp":"\#(fingerprint ?? own)","k":"\#(key)"}"#))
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
        guard let answerFingerprint, let own = RemoteSDP.fingerprint(sdp) else { return sdp }
        return sdp.replacingOccurrences(of: own, with: answerFingerprint)
    }
}

private func text(_ buffer: [CChar]) -> String {
    String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
}
