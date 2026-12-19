import Foundation
import Observation

/// The developers' self-test, in debug builds only, as Android's `SelfTestScreen`: it connects a profile of its own to
/// any game, shows the game's text, sends commands and, after "lua ", Lua, and lists every status the engine and the
/// profile give, which on Android are the heartbeat, Qt's start, the font, the counts of lines and Lua calls, and
/// libmudlet's load times. The app's IFrontend passes on line, tail, cleared and status for its profile, and the app's
/// IEngineHost engineStatus.
@MainActor @Observable
public final class SelfTest {
    /// The profile Connect saves and opens: a stored name, as Android's
    public static let profile = "Self-test"
    /// The game it offers first, Android's
    public static let suggestedHost = "aardmud.org"
    public static let telnetPort = 23
    /// The most of the game's lines kept
    public static let maxLines = 2_000

    /// The game's lines, the oldest first
    public private(set) var lines: [String] = []
    /// The line the game is still sending, as a prompt, or nil
    public private(set) var tail: String?
    /// How many lines have come, which keeps growing once lines is full, for the console to follow the newest
    public private(set) var received = 0
    /// The number of the oldest line kept, counting every line that came, so the console tells lines apart as the
    /// oldest are dropped
    public var firstLine: Int { received - lines.count }
    private var engineStatuses: [String: String] = [:]
    private var profileStatuses: [String: String] = [:]

    public init() {}

    /// Saves the self-test's profile with host, port and TLS, closing it first if it is open, and opens it beside the
    /// player's profiles, connected. A port that is no number, or none TCP has, is telnet's. False, doing nothing, for a
    /// host of only spaces. Refuses, doing nothing, where the player has a profile of its name, which names match
    /// ignoring case: one spelt otherwise, or with a login or reconnecting, which the self-test never sets, is the
    /// player's own. One spelt `Self-test` with neither is taken for the self-test's, the name it keeps for itself, as
    /// Android's.
    public func connect(_ control: any IEngineControl, host: String, port: String, tls: Bool) throws(EngineRefusal) -> Bool {
        let address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return false }
        let typed = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Self.telnetPort
        let number = (1...65_535).contains(typed) ? typed : Self.telnetPort
        let named = control.profiles().filter { $0.name.caseInsensitiveCompare(Self.profile) == .orderedSame }
        if let players = named.first(where: { $0.name != Self.profile || !$0.login.isEmpty || $0.autoReconnect }) {
            throw EngineRefusal("the player's own profile \(players.name) has the self-test's name")
        }
        // Opening one already open leaves it as it is, unconnected to the game now typed
        try? control.closeProfile(Self.profile)
        lines = []
        tail = nil
        profileStatuses = [:]
        try control.saveProfile(Profile(name: Self.profile, host: address, port: number, tls: tls))
        try control.openProfile(Self.profile, passwords: ProfilePasswords(), connect: true, alongside: true)
        return true
    }

    /// Sends text to the game, or runs what follows "lua " as Lua, as the desktop's input line does with `lua`
    public func submit(_ text: String, to engine: any IEngine) {
        if text.hasPrefix("lua ") {
            engine.runLua(String(text.dropFirst(4)))
        } else {
            engine.send(text)
        }
    }

    public func line(_ text: String) {
        lines.append(text)
        received += 1
        if lines.count > Self.maxLines { lines.removeFirst(lines.count - Self.maxLines) }
        tail = nil
    }

    public func tail(_ text: String) {
        tail = text
    }

    public func cleared() {
        lines = []
        tail = nil
    }

    public func status(_ key: String, value: String) {
        profileStatuses[key] = value
    }

    public func engineStatus(_ key: String, value: String) {
        engineStatuses[key] = value
    }

    /// Each of the engine's statuses and then each of the profile's, as "key: value", by key
    public var statusLines: [String] {
        func listed(_ statuses: [String: String]) -> [String] { statuses.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" } }
        return listed(engineStatuses) + listed(profileStatuses)
    }

    /// The columns and rows of a cell that fit a console of width and height, each from 1 to 65535, as Android's; nil
    /// for a cell with no size
    public static func screenSize(width: Double, height: Double, cellWidth: Double, cellHeight: Double) -> Size? {
        guard cellWidth > 0, cellHeight > 0 else { return nil }
        func fit(_ length: Double, _ cell: Double) -> Int { Int(min(max((length / cell).rounded(.down), 1), 65_535)) }
        return Size(width: fit(width, cellWidth), height: fit(height, cellHeight))
    }
}
