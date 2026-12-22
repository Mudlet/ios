import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#endif

/// A PC or server this device is paired with, as the pairing link of desktop Mudlet's "Play from your phone" carries it
/// (Android's docs/protocol.md, "Playing through Mudlet on a PC", and its RemotePairing.kt): the introducing server's
/// WebSocket, the id it knows the PC by, the SHA-256 fingerprint of the PC's DTLS certificate, as an SDP
/// `a=fingerprint` line writes it, and the secret this device proves its pairing with. Whoever holds it can play as the
/// player, so the secret is in no description of it.
public struct RemotePairing: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let server: String
    public let id: String
    public let fingerprint: String
    public let secret: Data

    // The payload's keys, as desktop's TRemoteAccess::pairingUrl() writes them
    private struct Payload: Codable {
        var s: String
        var id: String
        var fp: String
        var k: String
    }

    /// Several times a pairing link's length: what is pasted or scanned may be any text
    private static let maxText = 4096

    /// The pairing in a text, which is the link the QR code holds or has that link in it; nil if there is none.
    public static func parse(_ text: String) -> RemotePairing? {
        guard text.utf8.count <= maxText else { return nil }
        for word in text.split(whereSeparator: \.isWhitespace) {
            guard let scheme = word.range(of: "://"),
                  let hash = word[scheme.upperBound...].firstIndex(of: "#"), hash > scheme.upperBound
            else { continue }
            // A link in a sentence may have a bracket or a full stop after it
            let payload = word[word.index(after: hash)...].prefix(while: isBase64URL)
            if let json = base64URLDecoded(payload), let pairing = RemotePairing(json: String(decoding: json, as: UTF8.self)) {
                return pairing
            }
        }
        return nil
    }

    /// The pairing of a link's JSON, or of what `json` wrote; nil when any part of it is not usable.
    public init?(json: String) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)),
              let secret = Self.base64URLDecoded(payload.k[...]), secret.count >= 16,
              (16...64).contains(payload.id.utf8.count), payload.id.allSatisfy(Self.isBase64URL),
              let fingerprint = RemoteSDP.sha256(payload.fp), Self.webSocketAllowed(payload.s)
        else { return nil }
        // Written one way, so that the same pairing is equal however its link was
        let scheme = payload.s.prefix { $0 != ":" }
        self.server = scheme.lowercased() + payload.s.dropFirst(scheme.count)
        self.id = payload.id
        self.fingerprint = fingerprint
        self.secret = secret
    }

    /// The JSON the link's fragment carries, which `init(json:)` reads back and the Keychain keeps.
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Four strings, which JSONEncoder always writes
        let data = try! encoder.encode(Payload(s: server, id: id, fp: fingerprint, k: Self.base64URLEncoded(secret)))
        return String(decoding: data, as: UTF8.self)
    }

    /// The `mac` of an offer: the hex HMAC-SHA256, keyed with the secret, of this device's own fingerprint in its
    /// offer, which the PC checks before it answers (Mudlet's TRemoteIdentity::macFor).
    public func proof(of ownFingerprint: String) -> String {
        let message = Data(ownFingerprint.uppercased().utf8)
        #if canImport(CryptoKit)
            let mac = Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: secret)))
        #else
            let mac = LinuxSHA256.hmac(message, key: secret)
        #endif
        return mac.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }

    /// Whether an introducing server may be reached at the URL: over TLS, or plain only on this device, as Mudlet makes
    /// its links (TRemoteAccess::webSocketUrl). The fingerprint keeps another PC out either way, but over a plain
    /// WebSocket whoever is on the path sees the PC's id and both ends' addresses.
    static func webSocketAllowed(_ url: String) -> Bool {
        // A WebSocket's URL has no fragment (RFC 6455). One with a user name reads as another server's, as
        // wss://intro.example.org@evil.example does
        guard let parts = URLComponents(string: url, encodingInvalidCharacters: false), parts.fragment == nil,
              parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(), !host.isEmpty
        else { return false }
        switch parts.scheme?.lowercased() {
        case "wss": return true
        case "ws": return host == "localhost" || host == "[::1]" || host == "::1" || isLoopbackIPv4(host)
        default: return false
        }
    }

    // All four numbers, as 127.example.org is a name anyone can register
    private static func isLoopbackIPv4(_ host: String) -> Bool {
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false)
        return numbers.count == 4 && numbers[0] == "127"
            && numbers.allSatisfy { UInt8($0) != nil && $0.utf8.allSatisfy { (48...57).contains($0) } }
    }

    private static func isBase64URL(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_")
    }

    private static func base64URLDecoded(_ text: Substring) -> Data? {
        guard !text.isEmpty, text.allSatisfy(isBase64URL) else { return nil }
        let base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
    }

    private static func base64URLEncoded(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // The secret stays out of logs, crash reports and dump()
    public var description: String { "RemotePairing(\(server), \(id))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["server": server, "id": id]) }
}

/// What WebRTC's session descriptions say that this device checks.
public enum RemoteSDP {
    /// The SHA-256 fingerprint a description holds its sender to, upper case; nil unless it has exactly one fingerprint,
    /// a SHA-256 one. With more, which one DTLS is checked against depends on where each sits, so they are counted
    /// wherever they are in the text, as Mudlet's TRemotePeer::offerFingerprint counts them.
    public static func fingerprint(_ sdp: String) -> String? {
        let attribute = "a=fingerprint"
        // By bytes: a Character of the text may hold a letter and what combines with it, or a whole line break
        guard occurrences(of: attribute, in: sdp) == 1 else { return nil }
        for line in sdp.unicodeScalars.split(whereSeparator: { $0 == "\r" || $0 == "\n" }) {
            let line = String(line)
            guard line.lowercased().hasPrefix(attribute + ":") else { continue }
            let fields = line.dropFirst(attribute.count + 1).split(separator: " ", omittingEmptySubsequences: false)
            guard fields.count == 2, fields[0].lowercased() == "sha-256" else { return nil }
            return sha256(String(fields[1]))
        }
        return nil
    }

    /// A SHA-256 fingerprint in upper case, 32 bytes in hex with colons between them; nil for anything else.
    static func sha256(_ text: String) -> String? {
        let bytes = text.uppercased().split(separator: ":", omittingEmptySubsequences: false)
        guard bytes.count == 32,
              bytes.allSatisfy({ $0.utf8.count == 2 && $0.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) } })
        else { return nil }
        return bytes.joined(separator: ":")
    }

    private static func occurrences(of word: String, in text: String) -> Int {
        let word = Array(word.utf8)
        let text = text.utf8.map { (65...90).contains($0) ? $0 + 32 : $0 }
        guard text.count >= word.count else { return 0 }
        return (0...(text.count - word.count)).count { text[$0] == word[0] && text[$0..<($0 + word.count)].elementsEqual(word) }
    }
}

#if !canImport(CryptoKit)
    /// SHA-256 (FIPS 180-4) and its HMAC (RFC 2104) for the package's tests off Apple's platforms, which have no
    /// CryptoKit: the app never runs it.
    enum LinuxSHA256 {
        static func hmac(_ message: Data, key: Data) -> Data {
            var block = [UInt8](key.count > 64 ? hash(key) : key)
            block += [UInt8](repeating: 0, count: 64 - block.count)
            return hash(Data(block.map { $0 ^ 0x5C }) + hash(Data(block.map { $0 ^ 0x36 }) + message))
        }

        static func hash(_ data: Data) -> Data {
            var h: [UInt32] = roots(8) { $0.squareRoot() }
            let k: [UInt32] = roots(64) { cbrt($0) }
            var bytes = [UInt8](data) + [0x80]
            while bytes.count % 64 != 56 { bytes.append(0) }
            bytes += withUnsafeBytes(of: UInt64(data.count * 8).bigEndian, Array.init)
            func rotated(_ x: UInt32, _ n: UInt32) -> UInt32 { x >> n | x << (32 - n) }
            for start in stride(from: 0, to: bytes.count, by: 64) {
                var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(bytes[start + i * 4 + $1]) } }
                for i in 16..<64 {
                    let a = w[i - 15]
                    let b = w[i - 2]
                    let s0 = rotated(a, 7) ^ rotated(a, 18) ^ (a >> 3)
                    let s1 = rotated(b, 17) ^ rotated(b, 19) ^ (b >> 10)
                    w.append(w[i - 16] &+ s0 &+ w[i - 7] &+ s1)
                }
                var v = h
                for i in 0..<64 {
                    let s1 = rotated(v[4], 6) ^ rotated(v[4], 11) ^ rotated(v[4], 25)
                    let choice = (v[4] & v[5]) ^ (~v[4] & v[6])
                    let t1 = v[7] &+ s1 &+ choice &+ k[i] &+ w[i]
                    let s0 = rotated(v[0], 2) ^ rotated(v[0], 13) ^ rotated(v[0], 22)
                    let majority = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2])
                    v = [t1 &+ s0 &+ majority, v[0], v[1], v[2], v[3] &+ t1, v[4], v[5], v[6]]
                }
                for i in 0..<8 { h[i] = h[i] &+ v[i] }
            }
            return Data(h.flatMap { withUnsafeBytes(of: $0.bigEndian, Array.init) })
        }

        // The first 32 bits after the point of the roots of the first primes, which the standard's constants are
        private static func roots(_ count: Int, _ root: (Double) -> Double) -> [UInt32] {
            let primes = (2...311).filter { n in !(2..<n).contains { n % $0 == 0 } }
            return primes.prefix(count).map { n in
                let r = root(Double(n))
                return UInt32((r - r.rounded(.down)) * 4_294_967_296)
            }
        }
    }
#endif
