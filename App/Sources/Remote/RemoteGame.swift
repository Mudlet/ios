import Foundation
import MudletCore
import OSLog
import Observation

/// The game open in Mudlet on the paired PC, as the app's screens show it: `RemotePlay` with the `GameSession` that
/// draws it, kept while the screens come and go, as the PC sends only the lines after the last one had.
@MainActor
@Observable
final class RemoteGame {
    let play: RemotePlay
    /// The game's text and state here; nil until a screen shows it once paired
    private(set) var game: GameSession?
    /// What went wrong with the last thing the player did, until they do another
    private(set) var problem: String?
    /// The commands sent, the newest first: the PC does not say its own (Android's keeps them here too)
    private(set) var history: [String] = []
    /// The number of the line still being written that a line of the app's own last took, which is not that line
    private(set) var takenTail: Int?

    private let settings: AppSettings
    private let ready: () -> Bool
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Remote")

    /// ready is whether the Keychain holds nothing of an earlier install (`RemotePlay.init`): until then no pairing is
    /// read or made
    init(play: RemotePlay, settings: AppSettings, ready: @escaping () -> Bool) {
        self.play = play
        self.settings = settings
        self.ready = ready
        play.onFailure = { Self.log.error("The PC was not reached: \(String(describing: $0), privacy: .private)") }
    }

    func start(for screen: UUID) {
        play.start(for: screen)
        read()
    }

    func stop(for screen: UUID) { play.stop(for: screen) }

    /// Looks for the kept pairing, and again after a read that failed.
    func read() {
        guard ready() else {
            Self.log.error("An earlier install's Keychain items are still there: no pairing is read or made")
            return
        }
        play.read()
        if case .keychain(let error) = play.unread {
            Self.log.error("The pairing could not be read: \(error.status, privacy: .public)")
        }
        follow()
    }

    /// Pairs with the PC of a pasted link; nil once paired, or what to tell the player. The link is never logged, as it
    /// holds the secret.
    func pair(link: String) -> String? {
        guard let pairing = RemotePairing.parse(link) else { return String(localized: .remotePairInvalid) }
        // Forgotten only as the app starts
        guard ready() else { return String(localized: .remotePairNotReady) }
        guard play.pair(with: pairing) else { return String(localized: .remotePairNotKept) }
        follow()
        return nil
    }

    /// False if the PC could not be forgotten, and nothing has changed.
    func forget() -> Bool {
        guard play.forget() else { return false }
        follow()
        return true
    }

    /// Whether the line was put on the channel: until the PC has said what is in front there, none is
    /// (`RemoteEngine.isCaughtUp`). On a path that has just gone it may still not arrive.
    func send(_ line: String) -> Bool {
        guard act({ $0.send(line) }) else { return false }
        if !line.isEmpty, history.first != line { history = [line] + history.prefix(99) }
        return true
    }

    func sendHidden(_ secret: String) -> Bool { act { $0.sendHidden(secret) } }

    func dismissHidden() { _ = act { $0.dismissHidden() } }

    // Only once it can go: the game's session takes what comes next for the player's own doing
    func connect() {
        _ = act { _ in play.isCaughtUp ? game?.connectWhereItIs() : noticed(.notConnected) }
    }

    func disconnect() {
        _ = act { _ in play.isCaughtUp ? game?.disconnect() : noticed(.notConnected) }
    }

    // All the player does goes through here, which puts away what the last thing they did came to
    private func act(_ ask: (RemoteEngine) -> Void) -> Bool {
        problem = nil
        // The engine's own notice says why where this one lets it by
        if let engine = play.engine { ask(engine) } else { noticed(.notConnected) }
        return problem == nil
    }

    /// Whether a game is open in Mudlet there, which says "<name> loaded" of the one in front and "<name> closed" once
    /// it closes; nil until the PC has said all it has to
    var profileOpen: Bool? {
        guard play.isCaughtUp, let game else { return nil }
        return game.statuses["profile"]?.hasSuffix(" loaded") == true
    }

    /// The name of the game in front there, once all it has to say has come; nil for none
    var gameInFront: String? {
        guard profileOpen == true, let said = game?.statuses["profile"] else { return nil }
        return String(said.dropLast(" loaded".count))
    }

    // Another pairing is another game: its lines are not this one's
    private func follow() {
        guard game?.engine !== play.engine else { return }
        problem = nil
        history = []
        takenTail = nil
        guard let engine = play.engine else { return game = nil }
        let game = GameSession(name: String(localized: .remoteTitle), engine: engine, app: settings)
        // Here and not by the screen, which hears of it only once more lines may have come
        game.bringsNews = { [weak engine] in engine?.isCaughtUp == true }
        engine.frontend = game
        engine.onCaughtUp = { [weak self] in self?.problem = nil }
        engine.onNotice = { [weak self] in self?.noticed($0) }
        self.game = game
    }

    private func noticed(_ notice: RemoteEngine.Notice) {
        switch notice {
        case .newRun:
            game?.engineRestarted()
            mark(String(localized: .remoteNewRun))
            // The lines before all missed has come are not read out
            GameSession.post(String(localized: .remoteNewRun), assertive: false)
        case .linesMissed(let count): mark(String(localized: .remoteLinesMissed(Int(clamping: count))))
        case .notConnected:
            tell(play.state == .attached ? String(localized: .remoteNotSentYet) : String(localized: .remoteNotSent))
        // Before all missed has come, nothing the player did can be what it refuses
        case .refused where !play.isCaughtUp: break
        case .refused(let why): tell(String(localized: .remoteRefused(why)))
        }
    }

    /// A line of the app's own among the game's, which no script there changes: its number is none of the PC's
    private func mark(_ text: String) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let game, game.tailLine != nil { takenTail = game.linesAdded }
        game?.line(text, runs: [], isPrompt: false, time: now, lineId: 0)
    }

    private func tell(_ text: String) {
        problem = text
        GameSession.post(text, assertive: true)
    }
}

extension RemoteFailure {
    /// What the player is told, with what they can do about it
    var words: String {
        switch self {
        case .noServer: String(localized: .remoteFailedNoServer)
        case .noAnswer: String(localized: .remoteFailedNoAnswer)
        case .noPath: String(localized: .remoteFailedNoPath)
        case .notPaired: String(localized: .remoteFailedNotPaired)
        case .wrongPC: String(localized: .remoteFailedWrongPc)
        case .otherVersion: String(localized: .remoteFailedVersion)
        case .ended: String(localized: .remoteFailedEnded)
        // Its reason is in the log
        case .failed: String(localized: .remoteFailedOther)
        }
    }
}
