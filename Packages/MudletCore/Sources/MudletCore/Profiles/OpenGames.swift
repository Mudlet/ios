import Observation

/// One game open in the engine, as Android's `openProfiles` lists it.
public struct OpenGame: Sendable, Hashable, Identifiable {
    public var name: String
    public var state: ProfileState
    /// Its last `connection` status, empty until the first
    public var connection = ""
    /// The lines it showed since the player last saw it
    public var unread = 0
    /// The game asked for the player since they last saw it: a script's alert(), the game's bell, or Mudlet's "Notify
    /// on new data" while the app was away, each of which the engine tells as `IFrontend.attention`
    public var attention = false
    /// Its newest line that is no prompt and not blank, for a notification: the newest left once a script deleted
    /// it, as Android's engine takes it from what its console still shows
    public var latestText: String { textLines.last?.text ?? "" }
    /// Its newest such lines, oldest first, at most `OpenGames.textLinesKept`
    var textLines: [TextLine] = []

    /// A line of text with the engine's lineId, which `IFrontend.lineUpdated` names it by; 0 for one it never updates
    struct TextLine: Sendable, Hashable {
        var lineId: Int64
        var text: String
    }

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
    /// The most the engine opens at once, as on Android, where it was measured at about 10 MB a game after the first
    public static let most = 4

    /// The text lines kept of each game, for its newest text to fall back on as scripts delete lines
    static let textLinesKept = 100

    public private(set) var games: [OpenGame] = []
    /// The games' names in the order opened, which change only as one opens or closes, where `games` changes with each
    /// line: a view that needs no more than the names reads these, and is not drawn again for every line
    public private(set) var names: [String] = []
    /// The game the player looks at, the last opened unless they moved since
    public private(set) var front: String?
    /// Whether the app is in front; while it is not, every game's lines are unread, the front one's too. Set through
    /// `GameAlerts.appState`, which keeps the notices in step.
    public internal(set) var appActive: Bool {
        didSet { if appActive, let front { seen(front) } }
    }

    /// Told each time a game the player is not looking at gets a line or asks for attention, for `GameAlerts`
    weak var alerts: GameAlerts?

    /// `appActive` as the app starts, which may be in the background
    public init(appActive: Bool) {
        self.appActive = appActive
    }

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

    /// A game began to open, or one open was opened again: it becomes the front. One the engine restores does only
    /// when none is, as the restore reopens the front first and the rest behind it.
    public func opened(_ name: String, state: ProfileState) {
        if let i = index(of: name) {
            games[i].state = state
            // Another engine instance counts its lineIds from 1 again: what it updates are its own lines
            for j in games[i].textLines.indices { games[i].textLines[j].lineId = 0 }
        } else {
            games.append(OpenGame(name: name, state: state))
            names.append(name)
        }
        if state != .restoring || front == nil {
            moveFront(to: name)
        }
    }

    public func stateChanged(_ name: String, state: ProfileState) {
        update(name) { $0.state = state }
    }

    /// A game closed. If it was the front, the next one to the right takes over, else the one to the left, which is
    /// returned for the app to give the engine with `IEngineControl.setFront`; nil when the front stays or none is
    /// left.
    @discardableResult
    public func closed(_ name: String) -> String? {
        guard let i = index(of: name) else { return nil }
        games.remove(at: i)
        names.remove(at: i)
        guard front == name else { return nil }
        front = nil
        guard !games.isEmpty else { return nil }
        let next = games[min(i, games.count - 1)].name
        moveFront(to: next)
        return next
    }

    public func connectionChanged(_ name: String, connection: String) {
        update(name) { $0.connection = connection }
    }

    /// A line the game showed, a prompt too: unread unless it is the front one and the app is in front. `lineId` is
    /// the engine's, 0 for a line it never updates.
    public func line(_ name: String, text: String, isPrompt: Bool, lineId: Int64 = 0) {
        let unseen = !(appActive && front == name)
        update(name) {
            if Self.isText(text, isPrompt: isPrompt) {
                $0.textLines.append(OpenGame.TextLine(lineId: lineId, text: text))
                if $0.textLines.count > Self.textLinesKept { $0.textLines.removeFirst() }
            }
            if unseen { $0.unread += 1 }
        }
        if unseen, let game = game(name) { alerts?.waiting(game) }
    }

    /// A script changed or deleted a line already shown. It stays counted, as Android's engine counts it.
    public func lineUpdated(_ name: String, lineId: Int64, text: String, isPrompt: Bool, deleted: Bool) {
        update(name) {
            guard lineId != 0, let i = $0.textLines.lastIndex(where: { $0.lineId == lineId }) else { return }
            if !deleted && Self.isText(text, isPrompt: isPrompt) {
                $0.textLines[i].text = text
            } else {
                $0.textLines.remove(at: i)
            }
        }
    }

    /// The game's console was emptied, its newest text with it.
    public func cleared(_ name: String) {
        update(name) { $0.textLines.removeAll() }
    }

    private static func isText(_ text: String, isPrompt: Bool) -> Bool {
        !isPrompt && !text.allSatisfy(\.isWhitespace)
    }

    /// The game asked for the player's attention: kept until they see it, unless they are looking at it now
    public func attention(_ name: String) {
        let unseen = !(appActive && front == name)
        update(name) {
            if unseen { $0.attention = true }
        }
        if unseen, let game = game(name) { alerts?.waiting(game) }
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

extension OpenGame {
    /// Whether closing it would end a connection, or one on its way, from its last status alone: the app asks from
    /// the state its banner shows (`AppEngine.connectionState(of:)`), which knows Mudlet's reconnecting too.
    public var closeAsksFirst: Bool { ConnectionState(openGame: self).live }
}
