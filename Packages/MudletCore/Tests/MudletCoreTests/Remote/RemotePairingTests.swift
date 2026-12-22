import Foundation
import Testing

@testable import MudletCore

// Android's RemoteLinkTest, its pairing's and session description's cases, and what iOS adds to them
struct RemotePairingTests {
    private let secret = Data(0..<32)
    private let pcFingerprint = String(repeating: "AB:", count: 31) + "CD"

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// A link as Mudlet makes it, with some of its fields changed
    private func link(_ changed: [String: Any] = [:], page: String = "https://intro.example.org") -> String {
        let fields: [String: Any] = [
            "s": "wss://intro.example.org/ws", "id": "AAAAAAAAAAAAAAAAAAAAAA", "fp": pcFingerprint.lowercased(),
            "k": base64URL(secret),
        ]
        let json = try! JSONSerialization.data(withJSONObject: fields.merging(changed) { $1 })
        return page + "/#" + base64URL(json)
    }

    private func sdp(_ fingerprint: String) -> String {
        "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\na=group:BUNDLE 0\r\n"
            + "m=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\nc=IN IP4 0.0.0.0\r\n"
            + "a=fingerprint:sha-256 \(fingerprint)\r\na=setup:actpass\r\na=sctp-port:5000\r\n"
    }

    @Test func aPairingLinkAsMudletMakesItIsRead() throws {
        let read = try #require(RemotePairing.parse(link()))
        #expect(read.server == "wss://intro.example.org/ws")
        #expect(read.id == "AAAAAAAAAAAAAAAAAAAAAA")
        #expect(read.fingerprint == pcFingerprint)
        #expect(read.secret == secret)
        #expect(RemotePairing.parse("Pair with my PC: \(link()) (from Mudlet)") == read)
        #expect(RemotePairing.parse("(\(link())).") == read, "a bracket and a full stop after it are not the link's")
        #expect(RemotePairing.parse("See https://wiki.mudlet.org/#Phones, then\n\(link())") == read)
        #expect(RemotePairing(json: read.json) == read)
    }

    /// Most secrets have base64url's two letters of its own in them
    @Test func aSecretAndAnIdWithBase64URLsOwnLettersAreRead() throws {
        let id = "AAAAAAAA-AAAA_AAAAAAAA"
        let read = try #require(RemotePairing.parse(link(["id": id, "k": String(repeating: "-_", count: 21) + "8"])))
        #expect(read.id == id)
        #expect(read.secret == Data(base64Encoded: String(repeating: "+/", count: 21) + "8="))
        #expect(RemotePairing(json: read.json) == read)
    }

    /// A pairing kept by one version of the app is read by the next: the Keychain's JSON is a stored form
    @Test func theStoredJSONIsTheLinksAndUnchanged() throws {
        let read = try #require(RemotePairing.parse(link()))
        #expect(
            read.json == #"{"fp":"\#(pcFingerprint)","id":"AAAAAAAAAAAAAAAAAAAAAA","#
                + #""k":"AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8","s":"wss://intro.example.org/ws"}"#)
    }

    @Test(arguments: [
        ["s": "ws://intro.example.org/ws"], ["s": "ws://192.168.1.5:8765/ws"], ["s": "https://intro.example.org/ws"], ["s": "wss:///ws"], ["s": "wss"],
        // Names anyone can register, not this device
        ["s": "ws://127.evil.example/ws"], ["s": "ws://127.0.0.1.evil.example/ws"], ["s": "ws://localhost.evil.example/ws"],
        ["s": "ws://localhost@evil.example/ws"], ["s": "ws://127.0.0/ws"], ["s": "wss://intro.example.org/ws#x"],
        // Read as the server before the @, and would put a password in the logs
        ["s": "wss://intro.example.org@evil.example/ws"], ["s": "wss://user:pw@intro.example.org/ws"],
        ["fp": "AB:CD"], ["fp": ""], ["fp": String(repeating: "GG:", count: 31) + "GG"],
        ["fp": String(repeating: "AB", count: 32)], ["fp": String(repeating: "AB:", count: 32)],
        ["id": "short"], ["id": String(repeating: "A", count: 65)], ["id": "AAAAAAAAAAAAAAAA AAAA"],
        ["k": "AAEC"], ["k": ""], ["k": "not base64url!"], ["k": String(repeating: "A", count: 21)],
    ]) func aPairingThatCannotBeUsedIsNotRead(_ changed: [String: String]) {
        #expect(RemotePairing.parse(link(changed)) == nil)
    }

    @Test(arguments: [
        "", "https://intro.example.org/", "https://intro.example.org/#", "https://intro.example.org/#not-json", "://#e30",
        "https://intro.example.org/#e30", "https://intro.example.org/#W10",
    ]) func aTextWithNoPairingLinkInItIsNone(_ text: String) {
        #expect(RemotePairing.parse(text) == nil)
    }

    @Test func aFieldMissingOrOfAnotherKindIsNoPairing() {
        #expect(RemotePairing.parse(link(["k": 7])) == nil)
        #expect(RemotePairing(json: #"{"s":"wss://intro.example.org/ws"}"#) == nil)
        #expect(RemotePairing(json: "") == nil)
    }

    @Test(arguments: ["ws://127.0.0.1:8765/ws", "ws://localhost:8765/ws", "ws://[::1]:8765/ws"])
    func aPlainWebSocketIsTakenOnThisDeviceAlone(_ server: String) {
        #expect(RemotePairing.parse(link(["s": server]))?.server == server)
    }

    @Test func aServersSchemeIsKeptInLowerCase() {
        #expect(RemotePairing.parse(link(["s": "WSS://intro.example.org/ws"])) == RemotePairing.parse(link()))
    }

    @Test func aLongTextIsRefusedWithoutBeingLookedThrough() {
        #expect(RemotePairing.parse(String(repeating: " ", count: 4096) + link()) == nil)
        // Each a start of a link, in as long a text as is looked through
        let times = timesAsLong(500, 4000) { count in
            let text = String(repeating: "h://", count: count / 4)
            for _ in 0..<20 { _ = RemotePairing.parse(text) }
        }
        #expect(times < 24, "eight times the text takes \(times) times as long")
    }

    @Test func theProofIsTheHmacOfThisDevicesFingerprint() throws {
        // Python's hmac.new(bytes(range(32)), b"AB:...:CD", sha256).hexdigest(), as Mudlet's TRemoteIdentity::macFor
        let pairing = try #require(RemotePairing.parse(link()))
        let proof = "09b3f786a62878a6a22ac12a4febd9cef26d6a37bdb74daa08e7e1781c254e45"
        #expect(pairing.proof(of: pcFingerprint.lowercased()) == proof)
        #expect(pairing.proof(of: pcFingerprint) == proof)
    }

    @Test func theSecretIsInNoDescriptionOfAPairing() throws {
        let pairing = try #require(RemotePairing.parse(link()))
        var dumped = ""
        dump(pairing, to: &dumped)
        for text in ["\(pairing)", String(reflecting: pairing), "\([pairing])", "\(Optional(pairing) as Any)", dumped] {
            #expect(text.contains(pairing.id))
            #expect(!text.contains("secret"))
            #expect(!text.contains("32 bytes"))
            #expect(!text.contains(base64URL(secret)))
        }
    }

    @Test func onlyOneSha256FingerprintIsTaken() {
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint.lowercased())) == pcFingerprint)
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint).replacingOccurrences(of: "\r\n", with: "\n")) == pcFingerprint)
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint).replacingOccurrences(of: "sha-256", with: "SHA-256")) == pcFingerprint)
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint).replacingOccurrences(of: "sha-256", with: "sha-1")) == nil)
        #expect(RemoteSDP.fingerprint(sdp("AB:CD")) == nil)
        #expect(RemoteSDP.fingerprint("v=0\r\n") == nil)
        #expect(RemoteSDP.fingerprint("") == nil)
    }

    /// One that DTLS might be held to and this check not see would let an introducing server answer for the PC
    @Test(arguments: [
        "a=fingerprint:sha-256 ", "a=fingerprint:sha-1 ", "a=fingerprint:sha-256  ", "a=fingerprint:sha-256\t",
        "A=Fingerprint:sha-256 ", " a=fingerprint:sha-256 ", "a=fingerprint: sha-256 ", "a=fingerprint ",
    ]) func aSecondFingerprintHoweverItIsWrittenIsRefused(_ start: String) {
        let other = start + String(repeating: "EE:", count: 31) + "EF"
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint) + other + "\r\n") == nil)
        #expect(RemoteSDP.fingerprint(other + "\r\n" + sdp(pcFingerprint)) == nil)
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint) + other + "\u{301}\r\n") == nil, "with a combining mark")
        #expect(RemoteSDP.fingerprint(sdp(pcFingerprint).replacingOccurrences(of: "\r\na=setup", with: "\r" + other + "\r\na=setup")) == nil)
    }
}
