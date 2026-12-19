import Foundation

/// A game of Mudlet's list, as much of it as a link is matched against: its host, other hosts it answers at, its port
/// and whether it connects securely.
public protocol TelnetLinkGame {
    var host: String { get }
    var alternateHosts: [String] { get }
    var port: Int { get }
    var tls: Bool { get }
}

/// A `telnet://` or `telnets://` link to a game, as Mudlet's parseTelnetUri (src/TelnetUri.cpp) reads one: `host` in
/// its ASCII form, lowercase, so that a look-alike Unicode name shows as what it really connects to; `port` 23 when
/// the link names none, 992 for `telnets://`, which is TLS (`tls`) and takes no IP address, as a certificate names a
/// host. `login` is the link's user name, empty for none. A password in the link is dropped as it is read, never kept.
public struct TelnetLink: Sendable, Hashable, CustomStringConvertible {
    public let host: String
    public let port: Int
    public let tls: Bool
    public let login: String

    private init(host: String, port: Int, tls: Bool, login: String) {
        self.host = host
        self.port = port
        self.tls = tls
        self.login = login
    }

    /// The host and port as a player reads them, an IPv6 address in brackets.
    public var address: String { "\(hostForURL):\(port)" }

    /// The link again without anything the player has not seen, for the saved state and the route that carry it.
    public func encode() -> String {
        let user = login.isEmpty ? "" : Self.percentEncode(login) + "@"
        return "\(tls ? Self.telnets : Self.telnet)://\(user)\(hostForURL):\(port)"
    }

    /// The profile in `profiles` the link is for: the first, the last used, at its host and port, as desktop's
    /// findMatchingProfile looks. A `telnets://` link takes only one that connects securely, as the link cannot change
    /// the profile's setting, nor connect it in the clear when it asked for TLS.
    public func profileIn(_ profiles: [Profile]) -> Profile? {
        profiles.first { $0.port == port && ($0.tls || !tls) && sameHost($0.host) }
    }

    /// The game of Mudlet's in `games` at the link's address, under the same terms as `profileIn`.
    public func gameIn<Game: TelnetLinkGame>(_ games: [Game]) -> Game? {
        games.first { game in
            game.port == port && (game.tls || !tls) && ([game.host] + game.alternateHosts).contains(where: sameHost)
        }
    }

    /// A new profile for the link, which the player checks in the editor before it is saved. Its name is the host's
    /// first part with a capital, as desktop's createProfileForUri names one, an IPv6 address's with "-" for each ":"
    /// and "."; with "-2" and on after it while `taken` has it in any case; nil when none up to "-99" is free.
    public func newProfile(taken: some Collection<String>) -> Profile? {
        let base: String
        if host.contains(":") {
            // Desktop names one after its address, but Mudlet refuses ":" in a profile's name (`newNameProblem`)
            base = host.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: ".", with: "-")
        } else {
            let firstPart = host.firstIndex(of: ".").flatMap { $0 > host.startIndex ? host[..<$0] : nil } ?? host[...]
            base = firstPart.prefix(1).uppercased() + firstPart.dropFirst()
        }
        let lower = Set(taken.map { $0.lowercased() })
        let names = [base] + (2..<Self.maxSuffix).map { "\(base)-\($0)" }
        guard let name = names.first(where: { !lower.contains($0.lowercased()) }) else { return nil }
        return Profile(name: name, host: host, port: port, tls: tls, login: login, autoReconnect: false)
    }

    public var description: String { "TelnetLink(\(tls ? Self.telnets : Self.telnet)://\(address))" }

    // A profile's host as the player typed it, which may be Unicode or have spaces round it
    private func sameHost(_ other: String) -> Bool {
        let trimmed = other.trimmingCharacters(in: .whitespacesAndNewlines)
        guard host.contains(":") else { return Self.asciiHost(Self.droppingFinalDot(trimmed)) == host }
        // One address has many spellings: "::" for zeros, leading zeros, an IPv4 end
        let bare = trimmed.hasPrefix("[") && trimmed.hasSuffix("]") ? String(trimmed.dropFirst().dropLast()) : trimmed
        return Self.ipv6Groups(bare).map { $0 == Self.ipv6Groups(host) } ?? false
    }

    private var hostForURL: String { host.contains(":") ? "[\(host)]" : host }

    private static let telnet = "telnet"
    private static let telnets = "telnets"
    private static let telnetPort = 23
    private static let telnetsPort = 992
    private static let maxLink = 2048
    private static let maxLogin = 256
    private static let maxSuffix = 100

    /// `link` read as a game's address; nil for anything else, which nothing is to connect to.
    public static func parse(_ link: String) -> TelnetLink? {
        guard link.utf16.count <= maxLink, !link.unicodeScalars.contains(where: isSpaceOrControl),
            let schemeEnd = link.range(of: "://")
        else { return nil }
        let tls: Bool
        switch link[..<schemeEnd.lowerBound].lowercased() {
        case telnet: tls = false
        case telnets: tls = true
        default: return nil
        }
        // Scalars, not Characters: "/" or ":" with a combining mark after it is one Character, and would not end its
        // part, where desktop's QUrl ends it
        let rest = link.unicodeScalars[schemeEnd.upperBound...]
        // The path, query and fragment mean nothing to a telnet link, and desktop ignores them too
        let authority = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        let at = authority.lastIndex(of: "@")
        var login = ""
        if let at {
            guard let decoded = percentDecode(String(Substring(authority[..<at].prefix { $0 != ":" }))) else {
                return nil
            }
            login = decoded
        }
        guard login.utf16.count <= maxLogin, !login.unicodeScalars.contains(where: isUnseenInALogin) else { return nil }
        let hostPort = at.map { authority[authority.index(after: $0)...] } ?? authority

        let ipv6 = hostPort.first == "["
        let hostText: String
        let portText: String?
        if ipv6 {
            guard let close = hostPort.firstIndex(of: "]") else { return nil }
            hostText = String(Substring(hostPort[hostPort.index(after: hostPort.startIndex)..<close]))
            let after = hostPort[hostPort.index(after: close)...]
            if after.isEmpty {
                portText = nil
            } else if after.first == ":" {
                portText = String(Substring(after.dropFirst()))
            } else {
                return nil
            }
            guard isIPv6(hostText) else { return nil }
        } else if let colon = hostPort.firstIndex(of: ":") {
            hostText = String(Substring(hostPort[..<colon]))
            portText = String(Substring(hostPort[hostPort.index(after: colon)...]))
        } else {
            hostText = String(Substring(hostPort))
            portText = nil
        }

        let port: Int
        if let portText, !portText.isEmpty {
            guard portText.utf8.count <= 5, portText.utf8.allSatisfy({ (0x30...0x39).contains($0) }),
                let number = Int(portText), (1...65535).contains(number)
            else { return nil }
            port = number
        } else {
            port = tls ? telnetsPort : telnetPort
        }

        guard let host = ipv6 ? hostText.lowercased() : asciiHost(droppingFinalDot(hostText)) else { return nil }
        // A certificate is checked against a name: an address would connect to whatever the link chose, unchecked
        if tls && (ipv6 || isIPv4(host)) {
            return nil
        }
        let parsed = TelnetLink(host: host, port: port, tls: tls, login: login)
        // A login's escapes take up to nine characters for one: one too long to read back would be lost from the saved
        // state and the route
        return parsed.encode().utf16.count <= maxLink ? parsed : nil
    }

    // A format character (U+202E, U+200B) shows as nothing, or turns the text round it: the login would differ from
    // what the player reads in the editor
    private static func isUnseenInALogin(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: true
        default: false
        }
    }

    // As Java's isWhitespace, isISOControl and isSpaceChar together, which Android refuses a link for
    private static func isSpaceOrControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .spaceSeparator, .lineSeparator, .paragraphSeparator: true
        default: scalar.properties.isWhitespace
        }
    }

    private static func droppingFinalDot(_ host: String) -> String {
        host.hasSuffix(".") ? String(host.dropLast()) : host
    }

    // `host`'s ASCII form, lowercase, when it is a host name or an IPv4 address; nil when it is neither
    private static func asciiHost(_ host: String) -> String? {
        guard !host.isEmpty, !host.contains("%"), let ascii = IDNA.toASCII(host) else { return nil }
        let labels = ascii.split(separator: ".", omittingEmptySubsequences: false)
        // All numbers is an address, or nothing: inet_aton reads "1.2.3", "0x7f.0.0.1" and "010.0.0.1" as addresses,
        // and not the one the player reads (8.0.0.1 for the last)
        if labels.allSatisfy(isInetAtonNumber) && !isIPv4(ascii) {
            return nil
        }
        return ascii
    }

    // As inet_aton reads a part: decimal, octal after a "0", hex after "0x"
    private static func isInetAtonNumber(_ label: Substring) -> Bool {
        if label.hasPrefix("0x") || label.hasPrefix("0X") {
            return label.dropFirst(2).allSatisfy { $0.isASCII && $0.isHexDigit }
        }
        return !label.isEmpty && label.allSatisfy(\.isASCIIDigit)
    }

    // Four decimal parts, none with a leading zero, which inet_aton would read as octal
    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4
            && parts.allSatisfy { part in
                (1...3).contains(part.count) && part.allSatisfy(\.isASCIIDigit) && (Int(part) ?? 256) <= 255
                    && (part == "0" || !part.hasPrefix("0"))
            }
    }

    // An IPv6 address as RFC 4291 writes one, an IPv4 address possibly at its end; no zone, which names this
    // device's interface
    private static func isIPv6(_ text: String) -> Bool {
        guard !text.isEmpty, text.filter({ $0 == ":" }).count >= 2 else { return false }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2 else { return false }
        let all = halves.flatMap { $0.isEmpty ? [] : $0.components(separatedBy: ":") }
        let v4 = all.last.map { $0.contains(".") } ?? false
        if let last = all.last, v4, !isIPv4(last) || !text.hasSuffix(last) {
            return false
        }
        let hex = v4 ? all.dropLast() : all[...]
        guard hex.allSatisfy({ (1...4).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isHexDigit } })
        else { return false }
        let count = hex.count + (v4 ? 2 : 0)
        return halves.count == 2 ? count <= 7 : count == 8
    }

    // An IPv6 address's eight groups, nil when `text` is none
    private static func ipv6Groups(_ text: String) -> [UInt16]? {
        guard isIPv6(text) else { return nil }
        func groups(_ half: String) -> [UInt16] {
            half.isEmpty
                ? []
                : half.components(separatedBy: ":").flatMap { group -> [UInt16] in
                    guard group.contains(".") else { return [UInt16(group, radix: 16) ?? 0] }
                    let bytes = group.split(separator: ".").map { UInt16($0) ?? 0 }
                    return [bytes[0] << 8 | bytes[1], bytes[2] << 8 | bytes[3]]
                }
        }
        let halves = text.lowercased().components(separatedBy: "::").map(groups)
        guard halves.count == 2 else { return halves[0] }
        return halves[0] + Array(repeating: 0, count: 8 - halves[0].count - halves[1].count) + halves[1]
    }

    // RFC 3986's percent-decoding into UTF-8; nil for a broken escape or bytes that are not UTF-8
    private static func percentDecode(_ text: String) -> String? {
        var bytes: [UInt8] = []
        let utf8 = Array(text.utf8)
        var i = 0
        while i < utf8.count {
            if utf8[i] == UInt8(ascii: "%") {
                guard i + 2 < utf8.count, let high = hexValue(utf8[i + 1]), let low = hexValue(utf8[i + 2]) else {
                    return nil
                }
                bytes.append(high << 4 | low)
                i += 3
            } else {
                bytes.append(utf8[i])
                i += 1
            }
        }
        return String(validating: bytes, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    // As Java's URLEncoder keeps and escapes, but a space as "%20", which `percentDecode` reads back, not "+"
    private static func percentEncode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "*"),
                UInt8(ascii: "_"):
                out.unicodeScalars.append(Unicode.Scalar(byte))
            default:
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && ("0"..."9").contains(self) }
}

/// What a link opened from outside the app leads to, as desktop's handleTelnetUri: the player's profile at its
/// address, else the game of Mudlet's there they have no profile for yet, each connected once the player says yes;
/// else a new profile for the editor, nil when no name for it is free.
public enum GameLinkTarget<Game: TelnetLinkGame> {
    case profile(Profile)
    case game(Game)
    case newProfile(Profile?)
}

extension TelnetLink {
    /// Where the link leads among `profiles` and `offered`, Mudlet's games the player has no profile for. A new
    /// profile takes a name none of the profiles nor `gameNames`, all of Mudlet's games, has.
    public func target<Game: TelnetLinkGame>(profiles: [Profile], offered: [Game], gameNames: [String])
        -> GameLinkTarget<Game>
    {
        if let profile = profileIn(profiles) { return .profile(profile) }
        if let game = gameIn(offered) { return .game(game) }
        return .newProfile(newProfile(taken: profiles.map(\.name) + gameNames))
    }
}

extension TelnetLink {
    /// A link another app opened with Mudlet, as iOS hands it over.
    public static func parse(_ url: URL) -> TelnetLink? {
        if let link = parse(url.absoluteString) { return link }
        // A URL may hold a Unicode host percent-encoded, which parse refuses as no host's characters. A delimiter
        // decoded into the host would be read as a port, a login or the authority's end: another address than the
        // link spells, which desktop refuses.
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let scheme = parts.scheme,
            let host = parts.host, host != parts.percentEncodedHost,
            !host.unicodeScalars.contains(where: { ":@/?#[]%\\".unicodeScalars.contains($0) })
        else { return nil }
        let user = parts.percentEncodedUser.map { $0 + "@" } ?? ""
        let port = parts.port.map { ":\($0)" } ?? ""
        return parse("\(scheme)://\(user)\(host)\(port)")
    }
}
