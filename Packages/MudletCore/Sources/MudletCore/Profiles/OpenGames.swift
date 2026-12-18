import Observation

/// One game open in the engine, as Android's `openProfiles` lists it.
public struct OpenGame: Sendable, Hashable, Identifiable {
    public var name: String
    public var state: ProfileState
    /// Its last `connection` status, empty until the first
    public var connection = ""
    /// The lines it showed since the player last saw it
    public var unread = 0
    /// A script's alert(), the game's bell, or new text while the app was away asked for the player since
    public var attention = false
    /// Its newest line, for a notification
    public var latestText = ""

    public var id: String { name }

    public init(name: String, state: ProfileState) {
        self.name = name
        self.state = state
    }
}

/// The games open at once, as Android's engine counts them for its switcher (Android's `docs/multi-profile.md`): in the
/// order opened, which one the player looks at, and what each showed while they did not. The engine runs in the app,
/// so the app counts the lines it is given, where Android's engine counts them for a UI that may be detached.
@MainActor
@Observable
public final class OpenGames {
    /// The most open at once, as on Android, where it was measured at about 10 MB a game after the first
    public static let most = 4

    public private(set) var games: [OpenGame] = []
    /// The game the player looks at, the last opened unless they moved since
    public private(set) var front: String?
    /// Whether the app is in front; while it is not, every game's lines are unread, the front one's too
    public var appActive = true {
        didSet { if appActive, let front { seen(front) } }
    }

    public init() {}

    public var frontGame: OpenGame? { front.flatMap(game) }

    public func game(_ name: String) -> OpenGame? {
        games.first { $0.name == name }
    }

    public var canOpenAnother: Bool { games.count < Self.most }

    /// The front game's place among them from 1, and how many there are, as "game 2 of 3" says it
    public var frontPosition: (index: Int, count: Int)? {
        index(of: front).map { ($0 + 1, games.count) }
    }

    /// The lines the games other than the front one showed unseen, which the switcher's chip counts
    public var othersUnread: Int {
        games.filter { $0.name != front }.reduce(0) { $0 + $1.unread }
    }

    /// Whether a game other than the front one has unread lines or asks for the player, for the switcher's dot
    public var othersWaiting: Bool {
        games.contains { $0.name != front && ($0.unread > 0 || $0.attention) }
    }

    /// The game after the front one, none past the last: there is no wrap-around
    public var next: OpenGame? {
        index(of: front).flatMap { games.indices.contains($0 + 1) ? games[$0 + 1] : nil }
    }

    /// The game before the front one, none before the first
    public var previous: OpenGame? {
        index(of: front).flatMap { $0 > 0 ? games[$0 - 1] : nil }
    }

    // MARK: What the engine tells

    /// A game began to open, or one open was opened again: it becomes the front
    public func opened(_ name: String, state: ProfileState) {
        if let i = index(of: name) {
            games[i].state = state
        } else {
            games.append(OpenGame(name: name, state: state))
        }
        moveFront(to: name)
    }

    public func stateChanged(_ name: String, state: ProfileState) {
        update(name) { $0.state = state }
    }

    /// A game closed. If it was the front, the next one to the right takes over, else the one to the left.
    public func closed(_ name: String) {
        guard let i = index(of: name) else { return }
        games.remove(at: i)
        guard front == name else { return }
        front = nil
        if !games.isEmpty {
            moveFront(to: games[min(i, games.count - 1)].name)
        }
    }

    public func connectionChanged(_ name: String, connection: String) {
        update(name) { $0.connection = connection }
    }

    /// A line the game showed: unread unless it is the front one and the app is in front
    public func line(_ name: String, text: String) {
        update(name) {
            $0.latestText = text
            if !(appActive && front == name) { $0.unread += 1 }
        }
    }

    /// The game asked for the player's attention: kept until they see it, unless they are looking at it now
    public func attention(_ name: String) {
        update(name) {
            if !(appActive && front == name) { $0.attention = true }
        }
    }

    // MARK: What the player does

    /// Brings that game to the front, where its lines are seen. Returns whether it is open.
    @discardableResult
    public func setFront(_ name: String) -> Bool {
        guard index(of: name) != nil else { return false }
        moveFront(to: name)
        return true
    }

    private func moveFront(to name: String) {
        front = name
        if appActive { seen(name) }
    }

    private func seen(_ name: String) {
        update(name) {
            $0.unread = 0
            $0.attention = false
        }
    }

    private func index(of name: String?) -> Int? {
        games.firstIndex { $0.name == name }
    }

    private func update(_ name: String, _ change: (inout OpenGame) -> Void) {
        guard let i = index(of: name) else { return }
        change(&games[i])
    }
}
