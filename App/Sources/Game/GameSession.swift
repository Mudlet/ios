import Foundation
import MudletCore
import OSLog
import Observation
import SwiftUI
import UIKit

/// One line of the main console as the engine sent it, with the time it came, in milliseconds since the epoch.
struct ConsoleLine: Identifiable, Hashable, Sendable {
    let id: Int
    var text: String
    var runs: [ColorRun]
    var isPrompt: Bool
    var lineId: Int64
    var time: Int64
}

/// What one open profile shows, as the engine tells it through IFrontend; the game screen draws it. What the app
/// does not show yet is taken and dropped, so the engine's calls never fail.
@MainActor
@Observable
final class GameSession: IFrontend {
    let name: String
    let engine: any IEngine
    /// Where its unread lines, connection and calls for attention are counted for the switcher
    private weak var openGames: OpenGames?
    /// What the engine last said of the links the main console shows
    let links: MainConsoleLinks
    /// The game's newest lines, as many as `settings.screenLines` and up to `ScrollbackTrim.batch` more
    private(set) var lines: [ConsoleLine] = []
    /// How many lines the session has added, each one's `id` its place among them, which it keeps as older ones are
    /// dropped
    private(set) var linesAdded = 0
    /// How many times a script has cleared the main console, so a search over it starts again
    private(set) var clears = 0
    /// The number of the line still being written that a line of the app's own last took (`ownLine`)
    private(set) var takenTail: Int?
    /// How many times a script has changed the text of a line already added
    private(set) var rewrites = 0
    private(set) var tailLine: ConsoleLine?
    private(set) var statuses: [String: String] = [:]
    private(set) var consoleColors = ConsoleColors.of(nil)
    private(set) var stampsShown = false
    private(set) var hidesInput = false
    private(set) var historyLines: [String] = []
    private(set) var connection = Connection.disconnected
    // For the input line and the game screen's extras (App/Sources/Input, GameExtras)
    private(set) var sounds = Sounds()
    private(set) var scriptsStopped = false
    private(set) var recording = false
    /// The replay last saved, as the engine names it in the profile's log folder; empty before one
    private(set) var savedReplay = ""
    /// The saved replay the player may share, while no recording runs: Android's Share the replay
    var shareableReplay: String? { recording || savedReplay.isEmpty ? nil : savedReplay }
    private(set) var replay = Replay()
    private(set) var keyBindings: Set<KeyBinding> = []
    /// A script's sendCmdLine or a link's prompt: the line it puts on the input line, until shown
    var commandLineRequest: String?
    /// The profile's log folder, where Mudlet writes its logs and replays: under the engine's `profiles` folder, as
    /// Android finds it from the profile's name
    let logFolder: URL
    /// The ways out of the player's room, for the Room exits pad while it shows (`watchRoomExits`); nil while not known
    /// or not watched
    private(set) var roomExits: Set<MovementKey>?
    @ObservationIgnored private var playerExits: PlayerExits?
    /// Called with each line of the game's text, for the command suggestions
    var onLine: ((String) -> Void)?
    /// Connected or connecting: unchanged by an `error: …`, which the engine sends for a connect or disconnect it could
    /// not do, changing nothing
    private(set) var online = false {
        didSet { if online != oldValue { onlineChanged() } }
    }
    /// Called as `online` changes
    @ObservationIgnored var onlineChanged: () -> Void = {}
    /// Whether it is connected, and not only connecting
    @ObservationIgnored private(set) var linked = false
    /// Told each time the engine tells of the connection
    @ObservationIgnored var connectionTold: () -> Void = {}
    /// Whether the game screen came to this game from another, which its screen says as it shows it
    @ObservationIgnored var switchedTo = false
    /// What the connection's statuses say beyond the last one: dropped, unreachable, Mudlet retrying
    private var watch = ConnectionWatch()
    /// Waits for Mudlet's next attempt after a failed one, as ConnectionWatch.status asks
    @ObservationIgnored private var retryWait: Task<Void, Never>?
    /// The profile's "Reconnect automatically", as the engine lists it now
    private let autoReconnect: () -> Bool
    /// The game offers its secure port, for the player to take or decline
    private(set) var secureOffered = false
    /// The certificate a secure connection was refused for, while the player has not answered for it
    private(set) var refusedCertificate: RefusedCertificate?
    /// The certificate the last secure connection was refused for, answered for or not, which the game's Security
    /// settings say; nil once one was let through
    private(set) var lastRefusedCertificate: RefusedCertificate?
    /// The one the player put away unanswered: not asked again until another refusal, as on Android
    private var dismissedCertificate: RefusedCertificate?

    /// This game's own settings, as Mudlet keeps them with its profile; the game screen shows a change to them at once
    let settings: ProfileSettings
    /// The profile's script library, its Lua variables and its error console, as Android's ProfileSession has them:
    /// the console's entries kept while the library is closed, for its count of errors not seen
    let scripts: ScriptLibrary
    let variables: LuaVariables
    let errors: ErrorConsole
    /// What says the game's new text and scripts' speech by VoiceOver: one of the game screens' (`setAnnouncer`), each
    /// set while it shows the game, VoiceOver runs and its window is not in the background; else, of the game in front,
    /// the app's (`frontSpeech`)
    var announcer: ((String) -> Void)? {
        get {
            if let screensAnnouncer { return screensAnnouncer }
            guard openGames?.front == name, let speech = frontSpeech() else { return nil }
            return { speech.say($0) }
        }
        set { screensAnnouncer = newValue }
    }
    private var screensAnnouncer: ((String) -> Void)?
    /// The app's, for the front game while no screen shows it, as with the start screen, Settings or Help up: Android's
    /// `Announcer` is the app's, not its game screen's. nil while VoiceOver does not run or the app is away
    @ObservationIgnored var frontSpeech: () -> FrontGameSpeech? = { nil }
    /// Whether the lines not said yet wait for the last of the front game's said over another screen to end
    private var waitsForSpeech: Bool {
        screensAnnouncer == nil && openGames?.front == name && frontSpeech()?.busy == true
    }
    /// Whether a line is news as it comes, and not one missed while away, as a game on a PC first has them
    @ObservationIgnored var bringsNews: () -> Bool = { true }
    /// The announcers of the game screens showing the game, one each, as an iPad's windows can show the same game and
    /// one leaving keeps the other's
    private var screenAnnouncers: [UUID: (String) -> Void] = [:]
    /// Where its scripts' `showNotification()` goes, the app's notifications; none in a preview
    private let notifications: (any GameNotificationPosting)?
    /// What VoiceOver says whichever game shows, such as that this one, behind it, asks for the player
    @ObservationIgnored var saysAloud: (String) -> Void = { GameSession.post($0, assertive: false) }
    /// The game's lines not said yet, by their ids, so a script's change to a line changes what is said; past
    /// unannouncedLimit the oldest go, counted in unannouncedDropped
    private var unannounced: [(lineId: Int64, text: String, runs: [ColorRun])] = []
    private var unannouncedDropped = 0
    private var announcing: Task<Void, Never>?
    /// When the lines not said yet began to come: a game that never pauses is still heard
    private var unannouncedSince: ContinuousClock.Instant?
    /// A game line and a script's speech of the same words are read once
    private var echoes: SpeechEchoes {
        get { heard.echoes }
        set { heard.echoes = newValue }
    }
    /// The app's, one for all its games, as Android's `Announcer` has: speech may be said by another game than its own
    @ObservationIgnored var heard = Heard()
    final class Heard { var echoes = SpeechEchoes() }
    /// The clock, in milliseconds, that a line and speech of the same words are matched by; tests hold it still
    @ObservationIgnored var nowMs: () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }
    /// What VoiceOver is told of a script's announce(), with whether it is to interrupt; tests take it
    @ObservationIgnored var scriptAnnouncer: (_ text: String, _ assertive: Bool) -> Void = { text, assertive in
        GameSession.post(text, assertive: assertive)
    }

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "GameSession")

    /// The profile's own map, which this frontend gives its frames, its offered map's download and its map files
    let mapModel: AppMapModel

    /// The map a script's mapper window shows (a Geyser.Mapper, openMapWidget()'s dock), which this frontend gives the
    /// engine's mapper frames
    let mapperModel: AppMapModel

    /// The map the game offers, downloaded by itself once in the profile's life, with the game screen's notice of it
    let mapAutoDownload: MapAutoDownloader

    /// The windows, button bars and commands the profile's scripts made, which the game screen draws
    let scriptWindows: ScriptWindowsSession

    /// The profile's packages, which this frontend gives the engine's answers, for the package manager
    let packages: PackageManager

    /// Mudlet's package repository as the profile's package manager shows it, its index kept in the profile's folder
    let repository: PackageRepositoryBrowser<UIImage>

    /// Where a package file is put for the engine to read, each in a folder of its own, gone once the engine has
    /// answered: the caches' `packages`, as Android's
    static var packageDownloads: URL { URL.cachesDirectory.appending(path: "packages", directoryHint: .isDirectory) }

    /// app is the app's settings, which this game's own fall back on until Mudlet gives them, and which it is given as
    /// it loads if it was added in the app
    init(
        name: String, engine: any IEngine, app: AppSettings, openGames: OpenGames? = nil,
        notifications: (any GameNotificationPosting)? = nil, autoReconnect: @escaping () -> Bool = { false },
        repositoryFetch: @escaping RepositoryFetch = PackageRepository.https
    ) {
        self.name = name
        self.engine = engine
        self.autoReconnect = autoReconnect
        logFolder = LogFiles.folder(profiles: ReportCollector.profilesFolder, profile: name)
        self.openGames = openGames
        self.notifications = notifications
        settings = ProfileSettings(name: name, engine: engine, app: app)
        scripts = ScriptLibrary(engine: engine)
        variables = LuaVariables(engine: engine)
        errors = ErrorConsole(engine: engine)
        mapModel = AppMapModel(engine: engine, profile: name)
        mapperModel = AppMapModel(engine: engine, target: .mapper, profile: name)
        mapAutoDownload = MapAutoDownloader(profile: name, engine: engine, download: mapModel.download)
        scriptWindows = ScriptWindowsSession(engine: engine, profile: name)
        let downloads = Self.packageDownloads
        let packages = PackageManager(engine: engine) { PackageRepository.removeDownload($0, in: downloads) }
        self.packages = packages
        repository = PackageRepositoryBrowser(
            profileFolder: ReportCollector.profilesFolder.appending(path: name, directoryHint: .isDirectory),
            downloads: downloads, packages: packages, fetch: repositoryFetch, decode: { UIImage(data: $0) })
        links = MainConsoleLinks(engine: engine)
        playerExits = PlayerExits(
            roomInfo: { [engine] (room: Int) throws(EngineRefusal) -> RoomDetails in try engine.roomInfo(room) },
            onChange: { [weak self] in self?.roomExits = $0 },
            later: { [engine] ask in Task { @MainActor in engine.whenFree("exits", ask) } })
        // A label's web link opens in the app the system gives it to, as Android's does, which logs when none does
        scriptWindows.openWeb = { [log = Self.log] url in
            UIApplication.shared.open(url) { opened in
                if !opened { log.error("No app opens a label's \(url.scheme ?? "", privacy: .public): link") }
            }
        }
    }

    /// The player's answer to the secure port's offer: yes moves the game there and connects securely, no connects
    /// again where it was and asks no more, both as desktop Mudlet does. Throws why the engine did not take it.
    /// The offer goes whatever the engine says: asked again at once, a refusal that does not clear would loop.
    func answerSecureOffer(_ accept: Bool) throws {
        secureOffered = false
        // The connection ends for the next by the player's own doing, so no banner says it was lost
        playerActed(disconnecting: true)
        do {
            try engine.answerSecureOffer(accept)
        } catch {
            // It stays as it was, so a drop after this is a drop
            playerActed(disconnecting: false)
            throw error
        }
    }

    /// Why a link the player followed sent nothing, as desktop Mudlet says it in the game's window
    func whyLinkSentNothing() -> String {
        // A script may have changed the setting since it was read
        readSettings()
        return switch UnsentLink(setting: settings.value(AppSetting.gmcp), connected: linked) {
        case .settingOff: String(localized: .linkGmcpOff)
        case .notConnected: String(localized: .linkGmcpNotConnected)
        case .gameWithoutGmcp: String(localized: .linkGmcpNotAgreed)
        }
    }

    /// "Not now": the question goes, unanswered, till the game's next offer
    func postponeSecureOffer() {
        secureOffered = false
    }

    /// The certificate question put away unanswered: nothing is accepted. Only the certificate shown: one refused since
    /// is asked about in its turn. Returns whether it was put away.
    @discardableResult
    func dismissCertificate(_ shown: RefusedCertificate) -> Bool {
        guard refusedCertificate == shown else { return false }
        dismissedCertificate = shown
        refusedCertificate = nil
        return true
    }

    /// "Accept and connect": turns on the game's setting for each of the certificate's errors, as its Security settings
    /// would, and connects again. Only for a certificate those settings let through (`RefusedCertificate.switches`).
    func acceptCertificate(_ shown: RefusedCertificate, reconnectingTo profile: Profile?) throws {
        // The certificate the player saw: one refused since is asked about in its turn
        guard let certificate = refusedCertificate, certificate == shown else { return }
        let keys = certificate.switches.map(\.key)
        let values = Dictionary(uniqueKeysWithValues: keys.map { ($0, Variant.bool(true)) })
        // All or none: a setting taken while another was refused would stay on, unseen, after a Cancel. So the old
        // values are read first and written back on any refusal; the question stays, to be answered again
        let old = try engine.settings(keys)
        do throws(EngineRefusal) {
            let refused = try engine.setSettings(values)
            if let reason = refused.values.first { throw EngineRefusal(reason) }
        } catch {
            let restored = (try? engine.setSettings(old))?.isEmpty == true
            // The player is told what may be left on, where it could not be put back
            guard restored else { throw EngineRefusal(String(localized: .certificateSettingsLeft(error.reason))) }
            throw error
        }
        refusedCertificate = nil
        // Remembered as put away, as on Android: refused again with its switches already on, asking again would offer
        // nothing new
        dismissedCertificate = certificate
        reconnect(to: profile)
    }

    /// The game's "Blinking text": off, its blinking text is drawn still, in italics, as desktop Mudlet draws it
    var blinkText: Bool { settings.value(AppSetting.blinkText) }

    /// Whether the Room exits pad that `pad` names shows and wants `roomExits`
    func watchRoomExits(_ on: Bool, by pad: UUID) { playerExits?.watch(on, by: pad) }

    /// What VoiceOver hears as the game screen shows this game: its name and state when the screen came to it from
    /// another game, as Android's game screen says them, once; nil when the screen shows it again without a switch
    func appeared(state: ConnectionState?) -> String? {
        defer { switchedTo = false }
        guard switchedTo, let state else { return nil }
        return String(localized: .gameState(name, state.words))
    }
    /// Whether the main console shows each line's time before it, as the engine's status `timeStamps` says
    var timeStampsShown: Bool { statuses["timeStamps"] == "true" }

    /// The connection as the player sees it, through Mudlet's own reconnecting and retrying
    var connectionState: ConnectionState {
        watch.state(
            connection: statuses["connection"].flatMap { $0.isEmpty ? nil : $0 }, autoReconnect: autoReconnect(),
            certificateRefused: refusedCertificate != nil)
    }

    /// The banner under the title: the connection ended or is being dealt with without the player's Disconnect
    var banner: ConnectionState? {
        let state = connectionState
        return state.trouble ? state : nil
    }

    /// The player's Disconnect, or Stop while Mudlet reconnects or retries: the connection ends with no banner, unless
    /// a later attempt the player did not ask for fails
    func disconnect() {
        playerActed(disconnecting: true)
        engine.disconnectFromGame()
    }

    /// Reconnect, Reconnect now and Try again: connects to the profile's address again
    func reconnect(to profile: Profile?) {
        guard let profile else {
            Self.log.error("\(self.name, privacy: .private) not reconnected: the engine lists no profile of its name")
            return
        }
        playerActed(disconnecting: false)
        engine.connectTo(host: profile.host, port: profile.port, tls: profile.tls)
    }

    /// Connects a game on a PC, which knows its address itself and takes no other
    func connectWhereItIs() {
        playerActed(disconnecting: false)
        engine.connectTo(host: "", port: 0, tls: nil)
    }

    /// The engine is another run than the one before, whose connection says nothing of this one's: its first
    /// `disconnected` is no drop
    func engineRestarted() {
        anotherConnection()
        statuses["connection"] = nil
        online = false
    }

    /// How many times a PC has brought another game to its front than the one last there: not the first one it tells of,
    /// nor the same one after a restart
    private(set) var gamesInFront = 0
    @ObservationIgnored private var loadedThere: String?
    /// Whether a PC brought another game to its front, until its connection's status
    @ObservationIgnored private var profileChanged = false

    private func anotherConnection() {
        retryWait?.cancel()
        watch = ConnectionWatch()
    }

    /// How often the player connected or disconnected the game: a connect that waits is dropped once this has changed
    @ObservationIgnored private(set) var playerActions = 0

    private func playerActed(disconnecting: Bool) {
        playerActions += 1
        retryWait?.cancel()
        watch.playerActed(disconnecting: disconnecting)
    }

    func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64) {
        tailLine = nil
        lines.append(
            ConsoleLine(id: linesAdded, text: text, runs: runs, isPrompt: isPrompt, lineId: lineId, time: time))
        linesAdded += 1
        trimLines()
        onLine?(text)
        // Now and then, as each look at the lines goes through all of them
        if linesAdded.isMultiple(of: 64) {
            links.prune(to: lines.map { ($0.text, $0.runs) })
        }
        openGames?.line(name, text: text, isPrompt: isPrompt, lineId: lineId)
        speak(text, runs: runs, lineId: lineId)
    }

    /// A line of the app's own among the game's, which no script changes. The line still being written is not it, though
    /// it takes its number, and shows again only if the engine says it again
    func ownLine(_ text: String) {
        if tailLine != nil { takenTail = linesAdded }
        line(text, runs: [], isPrompt: false, time: Int64(Date().timeIntervalSince1970 * 1000), lineId: 0)
    }

    // Android's Announcer's: lines this close together are said as one, a steady stream still each MAX_WAIT, and a
    // burst of more than burstLines as its count and its last burstTail
    static let quiet = Duration.milliseconds(300)
    static let maxWait = Duration.seconds(2)
    static let burstLines = 5
    static let burstTail = 3
    static let unannouncedLimit = 200
    static let speechCheck = Duration.milliseconds(250)

    /// VoiceOver says the game's new lines a moment after they stop coming, as one announcement, so a burst is not
    /// cut off line by line, as Android's TalkBack does.
    private func speak(_ text: String, runs: [ColorRun], lineId: Int64) {
        guard readsNewText, bringsNews(), !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if echoes.lineEchoesSpeech(text, nowMs: nowMs()) { return }
        if unannounced.count == Self.unannouncedLimit {
            unannounced.removeFirst()
            unannouncedDropped += 1
        }
        unannounced.append((lineId, text, runs))
        // Answered by the time it is said, whether or not the console has drawn the line
        for span in ConsoleLinks.linkSpans(runs, length: text.utf16.count) { links.request(span.link) }
        let now = ContinuousClock.now
        let since = unannouncedSince ?? now
        unannouncedSince = since
        let wait = min(Self.quiet, max(.zero, since + Self.maxWait - now))
        announcing?.cancel()
        // Past the longest wait, said now: a task a next line would cancel might never run in a flood
        if wait == .zero, !waitsForSpeech {
            sayUnannounced()
            return
        }
        announcing = Task { [weak self] in
            try? await Task.sleep(for: wait)
            while !Task.isCancelled, self?.waitsForSpeech == true { try? await Task.sleep(for: Self.speechCheck) }
            guard !Task.isCancelled, let self else { return }
            self.sayUnannounced()
        }
    }

    /// A line waiting to be said, what the game conceals in it as blanks. Its links are asked about here, as the console
    /// may show none of it
    private func readable(_ line: (lineId: Int64, text: String, runs: [ColorRun])) -> String {
        let ids = Set(line.runs.map(\.link)).subtracting([0])
        for id in ids { links.request(id) }
        let links = ids.filter { self.links.info($0)?.concealed == true }
        return ConsoleLinks.concealed(
            line.text,
            runs: ConsoleLinks.linkRuns(line.runs) { links.contains($0) ? ConsoleLink(concealed: true) : nil })
    }

    // Asked as a line comes and again as it is said, as on Android: the player may have turned it off meanwhile
    private var readsNewText: Bool { announcer != nil && settings.value(AppSetting.readNewText) }

    private func sayUnannounced() {
        if let said = takeUnannounced() { announcer?(said) }
    }

    // The first `first` lines not said yet (all of them by default), and those dropped before them, as one
    // announcement; nil for none, or where none are to be said. Only the lines said are recorded as read, so a script's
    // speech of the others is not taken for their echo.
    private func takeUnannounced(first: Int? = nil) -> String? {
        let taken = first ?? unannounced.count
        let lines = unannounced.prefix(taken).map(readable)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let count = lines.count + unannouncedDropped
        unannounced.removeFirst(taken)
        unannouncedDropped = 0
        if unannounced.isEmpty { unannouncedSince = nil }
        guard !lines.isEmpty, readsNewText else { return nil }
        let said = count <= Self.burstLines ? lines : Array(lines.suffix(Self.burstTail))
        for line in said { echoes.lineRead(line, nowMs: nowMs()) }
        let text = said.joined(separator: "\n")
        return count <= Self.burstLines ? text : String(localized: .announceBurst(count)) + " " + text
    }

    /// Sets the announcer of one game screen, nil as it goes, and `announcer` to one of those left
    func setAnnouncer(_ announcer: ((String) -> Void)?, screen: UUID) {
        screenAnnouncers[screen] = announcer
        screensAnnouncer = screenAnnouncers.values.first
    }

    /// Whether a line of the same words as a script's speech waits to be read
    func awaitsReading(_ text: String) -> Bool { SpeechEchoes.indexOfSame(unannounced.map(\.text), text) >= 0 }

    /// Once the lines waiting to be read are read
    func linesRead() async { await announcing?.value }

    /// A script's ttsSpeak(), said by VoiceOver while it runs and the game shows or is in front (`announcer`); false
    /// for the engine's own text to speech to say it. A line still waiting to be read is said by the speech instead,
    /// after the lines that came before it, and speech of a line just read is dropped. Never kept waiting itself, as
    /// lines are for `waitsForSpeech`: nothing else would say it once the app is away or another game in front.
    func scriptSpeech(_ text: String) -> Bool {
        guard let linesAnnouncer = announcer else { return false }
        // Not one of those the lines wait for: a script that never stops speaking would keep them unread
        let announcer = screensAnnouncer ?? frontSpeech().map { speech in { speech.sayBeside($0) } } ?? linesAnnouncer
        let waiting = SpeechEchoes.indexOfSame(unannounced.map(\.text), text)
        if waiting >= 0 {
            // The line is answered here: a record of the speech would take the game's next same line too
            unannounced.remove(at: waiting)
            // One announcement, as an unqueued one after the lines before would cut them off
            if waiting > 0, let before = takeUnannounced(first: waiting) {
                announcer(before + "\n" + text)
                return true
            }
        } else if echoes.speechEchoesLine(text, nowMs: nowMs()) {
            return true
        } else {
            echoes.speechSaid(text, nowMs: nowMs())
        }
        announcer(text)
        return true
    }

    private func trimLines() {
        let excess = ScrollbackTrim.excess(kept: lines.count, most: settings.screenLines)
        if excess > 0 { lines.removeFirst(excess) }
    }

    func lineUpdated(_ lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool) {
        // Before the guard: the switcher keeps lines the console has already let go
        openGames?.lineUpdated(name, lineId: lineId, text: text, isPrompt: isPrompt, deleted: deleted)
        guard lineId != 0, let at = lines.lastIndex(where: { $0.lineId == lineId }) else { return }
        // Removed, not kept empty as LineUpdates keeps it: the console finds each line by its `id`, which the others
        // keep, SearchedLines gives the gap its number, and Jump to newest counts by linesAdded
        if deleted {
            lines.remove(at: at)
        } else {
            lines[at].text = text
            lines[at].runs = runs
            lines[at].isPrompt = isPrompt
            rewrites += 1
        }
        // A script's gag or rewrite reaches what is still to be said too
        if let queued = unannounced.firstIndex(where: { $0.lineId == lineId }) {
            if deleted || text.trimmingCharacters(in: .whitespaces).isEmpty {
                unannounced.remove(at: queued)
            } else {
                unannounced[queued].text = text
                unannounced[queued].runs = runs
            }
        }
    }

    func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64) {
        tailLine =
            text.isEmpty
            ? nil : ConsoleLine(id: -1, text: text, runs: runs, isPrompt: isPrompt, lineId: 0, time: time)
    }

    func cleared() {
        openGames?.cleared(name)
        lines.removeAll()
        tailLine = nil
        clears += 1
        // What came before the clear is still said, now, and the next burst starts afresh; or, where it waits for the
        // last to end, then
        if !waitsForSpeech {
            announcing?.cancel()
            sayUnannounced()
        }
    }

    /// Reads the game's settings from Mudlet again, as the game screen shows and as the connection changes, where a
    /// script's setConfig() may have changed one. If Mudlet refuses, the values read last stay.
    func readSettings() {
        engine.whenFree("settings") { [weak self] in
            guard let self else { return }
            do throws(EngineRefusal) {
                try settings.refresh()
            } catch {
                Self.log.error("\(self.name, privacy: .private) settings not read: \(error.reason, privacy: .private)")
            }
            trimLines()
        }
    }

    /// As Android's ProfileSession: a game added in the app is given the app's settings as its profile loads
    private func profileLoaded() {
        do {
            // The keys Mudlet refused are not offered again, as on Android; the log keeps why
            for (setting, why) in try settings.loaded() {
                Self.log.error(
                    "\(self.name, privacy: .private) refused \(setting, privacy: .public): \(why, privacy: .private)")
            }
        } catch {
            Self.log.error(
                "\(self.name, privacy: .private) app's settings not given or read: \(error.reason, privacy: .private)")
            readSettings()
        }
    }

    func status(_ key: String, value: String) {
        let was = statuses[key]
        statuses[key] = value
        if key == "consoleColors" { consoleColors = ConsoleColors.of(value) }
        if key == "timeStamps" { stampsShown = value == "true" }
        // A PC serves whichever game is in front there: another's connection is no drop of the one before
        if key == "profile", was != value, engine is RemoteEngine {
            anotherConnection()
            profileChanged = true
            if value.hasSuffix(" loaded") {
                if let loadedThere, loadedThere != value { gamesInFront += 1 }
                loadedThere = value
            }
        }
        if key == "profile" && value.hasSuffix(" loaded") {
            engine.whenFree("loaded") { [weak self] in self?.profileLoaded() }
        }
        if key == "connection" {
            openGames?.connectionChanged(name, connection: value)
            readSettings()
            let new = Connection(status: value)
            let own = profileChanged && (engine as? RemoteEngine)?.frontJustChanged == true ? nil : was
            profileChanged = false
            switch watch.status(was: own, now: value, autoReconnect: autoReconnect()) {
            case .start:
                retryWait?.cancel()
                retryWait = Task { [weak self] in
                    try? await Task.sleep(for: ConnectionWatch.retryWait)
                    guard !Task.isCancelled else { return }
                    self?.watch.noRetry()
                }
            case .stop: retryWait?.cancel()
            case .keep: break
            }
            connection = new
            switch new {
            case .connecting, .connected: (online, linked) = (true, new == .connected)
            case .disconnected: (online, linked) = (false, false)
            // A connect or a disconnect the engine could not do, which leaves the connection as it was
            case .error: break
            }
            settings.isConnected = linked
            connectionTold()
        }
    }
    func hiddenInput(_ wanted: Bool) { hidesInput = wanted }
    func history(_ lines: [String]) { historyLines = lines }

    func notify(title: String, text: String, expireMs: Int) {
        notifications?.postTell(game: name, title: title, text: text, expireMs: expireMs)
    }
    func commandLine(_ text: String) { if !hidesInput { commandLineRequest = text } }
    /// A script's announce(), in any game, the one in front or not, while the app is not in the background: Android's
    /// screen reader is told it wherever the player is in the app. `ScriptAnnouncement` decides its name and priority.
    func announce(_ text: String, assertive: Bool) {
        guard openGames?.appActive != false,
            let said = ScriptAnnouncement(text, assertive: assertive, game: name, front: openGames?.front)
        else { return }
        let spoken = said.game.map { String(localized: .gameAnnounce($0, said.text)) } ?? said.text
        scriptAnnouncer(spoken, said.assertive)
    }

    static func post(_ text: String, assertive: Bool) {
        // .low waits for what VoiceOver is saying, as Android's polite live region does; .default would cut it off
        var spoken = AttributedString(text)
        spoken.accessibilitySpeechAnnouncementPriority = assertive ? .high : .low
        AccessibilityNotification.Announcement(spoken).post()
    }

    func linksChanged(_ ids: [Int]) { links.linksChanged(ids) }
    func attention(_ ms: Int) {
        let asked = openGames?.game(name)?.attention ?? false
        openGames?.attention(name)
        // Once until the player sees it, and never for the game in front, as Android's ProfileSession says it; not in
        // the background, where VoiceOver says no announcement
        if !asked, openGames?.game(name)?.attention == true, openGames?.front != name, openGames?.appActive != false {
            saysAloud(String(localized: .gameAttentionAnnounce(name)))
        }
    }
    func moveTypedLine() {}
    func windows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) {
        scriptWindows.windows(windows, labels: labels, textBoxes: textBoxes)
    }
    func windowText(_ window: String, text: WindowText) { scriptWindows.windowText(window, text: text) }
    func mainArea(_ area: MainArea) { scriptWindows.mainArea(area) }
    func windowCommandLine(_ name: String, text: String) { scriptWindows.windowCommandLine(name, text: text) }
    func buttonBars(_ bars: [ButtonBar]) { scriptWindows.buttonBars(bars) }
    func commands(_ commands: [AddonCommandInfo]) { scriptWindows.commands(commands) }
    func keyBindings(_ bindings: [KeyBinding]) {
        keyBindings = Set(bindings)
        scriptWindows.keyBindings(bindings)
    }
    func map(_ frame: MapFrame?) {
        mapperModel.onFrame(frame)
        playerExits?.onFrame(.mapper, view: frame?.view)
    }
    func appMap(_ frame: MapFrame?) {
        mapModel.onFrame(frame)
        playerExits?.onFrame(.app, view: frame?.view)
    }
    func mapDownload(_ download: MapDownload) {
        mapModel.download.onMapDownload(download)
        mapAutoDownload.onMapDownload(download)
    }
    func mapFile(_ file: MapFile) { mapModel.files.onMapFile(file) }
    func sounds(_ sounds: Sounds) { self.sounds = sounds }
    func packagesChanged() {
        engine.whenFree("packages") { [weak self] in self?.packages.packagesChanged() }
    }
    func packageInstalled(_ path: String, result: PackageInstallResult, error: String) {
        packages.packageInstalled(path, result: result, error: error)
    }
    func errorConsoleEntry(_ entry: ErrorConsoleEntry) { errors.entryAdded(entry) }
    func errorConsoleCleared() { errors.cleared() }
    func secureOffer(_ offered: Bool) { secureOffered = offered }

    func certificateRefused(_ certificate: RefusedCertificate?) {
        if certificate == nil { dismissedCertificate = nil }
        lastRefusedCertificate = certificate
        refusedCertificate = certificate == dismissedCertificate ? nil : certificate
    }
    func scriptsStopped(_ stopped: Bool) { scriptsStopped = stopped }
    func replayRecording(_ recording: Bool, file: String) {
        self.recording = recording
        savedReplay = file
    }
    func replay(_ replay: Replay) { self.replay = replay }
}
