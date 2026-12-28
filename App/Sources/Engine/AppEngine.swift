import Foundation
import MudletCore
import MudletCoreTesting
import MudletEngine
import OSLog
import Observation
import UIKit

/// The app's side of the engine: its profiles, the games open, and the passwords the engine does not keep. It is the
/// engine's IEngineHost, and gives each profile that opens a GameSession as its frontend.
@MainActor
@Observable
final class AppEngine: IEngineHost {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Engine")
    let control: any IEngineControl
    private(set) var profiles: [Profile] = []
    /// Whether start() has started the engine, or asked it to start once the one before has stopped
    private(set) var started: Bool
    /// Starts an engine made before its host, as the real one is, and says whether it runs then: one that waits for
    /// another to stop lists no profile until it runs, and tells profilesChanged then. Nil for one that runs as it is
    /// made, as the fake one
    private let startEngine: (@MainActor (any IEngineHost) -> Bool)?
    /// Whether the engine runs, so its list of profiles is its own: not before start(), nor while it waits
    private(set) var running: Bool
    /// The games open, in the order opened
    private(set) var games: [GameSession] = []
    /// The profile last deleted, by name, until the start screen is used (Android's `DeletedProfile`); kept while the
    /// player is elsewhere, as nothing outside the list uses it
    private(set) var deleted: String?
    /// The game a connect asked to show, once it is open, or one the engine restored after a kill
    private(set) var shown: ShownGame?
    /// A refusal of a connect that waited for its game's close, for the window that asked, as the connect itself had
    /// returned; or what went wrong as the engine restored a game, for any window
    private(set) var lateRefusals: [LateRefusal] = []
    var lateRefusal: LateRefusal? { lateRefusals.last }
    /// The open games as the switcher shows them: which is in front, and what the others showed unseen
    let openGames = OpenGames(appActive: true)
    /// Whether VoiceOver is on; tests take it
    @ObservationIgnored var voiceOverRuns: () -> Bool = { UIAccessibility.isVoiceOverRunning }
    @ObservationIgnored private let heard = GameSession.Heard()
    @ObservationIgnored private lazy var frontGameSpeech = FrontGameSpeech()
    let passwords: PasswordStore
    /// The app's settings, the one copy every game's own settings fall back on until Mudlet gives them
    let settings: AppSettings
    /// The font of the games' text, which settings keep
    let fonts: ConsoleFonts
    /// The open games' states, by name in lower case: `openGames.games` changes with each line of a game
    /// behind the front one, which the editor reading it would be drawn again for
    private var states: [String: ProfileState] = [:]
    /// The "new game text" notifications, from what openGames counts while the app is away
    let alerts: GameAlerts
    /// What posts the notifications: the app's `GameNotifications`, or a test's record
    private let notifications: any GameNotificationPosting
    private let quietFrontend: QuietFrontend
    /// How the games' package managers reach Mudlet's package repository
    private let repositoryFetch: RepositoryFetch
    /// Opens a game script's web pages while the app is in front and a game screen with
    /// opensScriptWebPages(_:) shows
    let webPages: ScriptWebPageOpener
    /// A script's file pick, which the window over one scene's shows (`shownIn`, `scriptFileRequests`)
    let fileRequests = ScriptFileRequests()
    #if DEBUG
        /// The developers' self-test, fed by its profile's frontend and the engine's statuses
        let selfTest = SelfTest()
        /// The self-test profile's engine, while it is open
        private(set) var selfTestSession: (any IEngine)?
        /// Kept here, as an engine holds its frontend weakly
        private var selfTestFrontend: SelfTestFrontend?
        /// Counts the self-test's opens, so a close put off for one leaves a later one be
        private var selfTestOpens = 0

        /// Set while the self-test's screen shows: its profile opening at any other time (the engine's restore after
        /// a kill, Open offline, a Connect whose open came after the screen went) is closed at once, as nothing would
        /// show it
        var selfTestShown = false

        /// Whether the profile is the self-test's, as SelfTest.connect tells it: spelt as it spells it, with no login
        /// and no reconnecting; any other is the player's own, a game like the others
        func isSelfTest(_ name: String) -> Bool {
            // One open as a game stays a game, whatever its stored profile now says
            guard name == SelfTest.profile, game(name) == nil else { return false }
            // The engine's list, not the one kept here, which a restore or the self-test's own save may be ahead of
            guard let stored = control.profiles().first(where: { $0.name == name }) else { return true }
            return stored.login.isEmpty && !stored.autoReconnect
        }
    #endif

    /// Where start() records that this install has run, under `installRunKey`
    private let defaults: UserDefaults
    /// What the game screen measured, which a profile's scripts read from their first line
    let startSizes: StartSizesKeeper
    /// Whether start() has looked for a first run
    private var firstRunChecked = false
    /// The profiles connects opened whose profileOpened may yet come, each with the window that asked, by their names
    /// in lower case
    private var openings: [String: Opening] = [:]
    /// The opens asked of the engine it has not answered: the profile list is read again once none is left
    private var opensUnanswered = 0
    /// The games the player has brought to the front, counted: a load that ends after another is takes nothing over
    private var frontsChosen = 0
    /// The opens asked of the engine, counted, so an answer is taken by its own open only
    private var opensAsked = 0
    /// The profiles the app has begun to close, by name in lower case, before the engine's profileState closing, which
    /// comes later (`states` has it then): the engine refuses to open one until it has closed
    private var closingHere: Set<String> = []
    /// How many profilePasswordGiven are still to come of the passwords givePasswords gave, by name in lower case
    private var givenUntold: [String: Int] = [:]
    /// The profiles whose restored run closed before givePasswords reached the engine, by name in lower case: the
    /// engine opened a new run with them, which nobody asked for
    private var openedByPasswords: Set<String> = []
    /// The profiles whose stored passwords changed while no running game of theirs could be given them (none open,
    /// one opening the engine has not told of, or one closing), or could not be read for a restored one, by name in
    /// lower case: each read of the stored passwords for a run clears its name, and a run told of, running on after a
    /// refused close, or connected again by the player is given them
    private var passwordsUntaken: Set<String> = []
    /// The open games, by name in lower case, whose connect the engine was asked for as an open, and whether it has
    /// answered: it answers at once, and connects once no other game loads
    private var connectsAsked: [String: Bool] = [:]
    /// How many connects of each game were refused after they were asked for, by name in lower case
    private var connectsRefused: [String: Int] = [:]
    /// Open games the player asked to connect again while the engine loaded another, by name in lower case, with the
    /// window that asked last, the run it was asked of and that run's `playerActions` then
    private var connectsWaiting: [String: (window: UUID?, game: GameSession, actions: Int)] = [:]

    /// The engine the app runs: the real one, not yet started (`start()`), its files in `configDir` or, given none,
    /// the app's; or with the launch argument `-fakeEngine YES` (`fake`) MudletCoreTesting's FakeEngineControl with
    /// `profiles`, for previews and the UI tests that need no game.
    static func make(
        fake: Bool = AppEngine.launchedWithFakeEngine, profiles: [Profile] = [], configDir: String = ""
    ) -> AppEngine {
        let settings = AppSettings(store: UserDefaults.standard)
        if fake {
            // In memory, as the fake engine's profiles are: it has none at each launch, which start() takes for a
            // first run and would forget the Keychain's passwords for
            let control = FakeEngineControl(host: nil, profiles: profiles)
            // As Mudlet starts a profile, so the settings it keeps take changes
            control.settings = Dictionary(
                uniqueKeysWithValues: AppSetting.mudletSettings.map { ($0.key, $0.mudletDefaultVariant) })
            let engine = AppEngine(
                passwords: PasswordStore(items: MemorySecrets()), control: control, settings: settings,
                repositoryFetch: noRepository)
            control.host = engine
            return engine
        }
        let live = LiveEngineControl(configDir: configDir)
        return AppEngine(
            passwords: PasswordStore(items: KeychainSecrets()), control: live, settings: settings,
            startEngine: { host in
                live.start(host: host)
                return live.isRunning
            })
    }

    /// The fake engine's games' way to Mudlet's package repository, which refuses every request: they are the UI tests'
    /// and the previews', which never reach GitHub
    nonisolated static let noRepository: RepositoryFetch = { _ in throw RepositoryFetchError.notAllowed }

    /// The launch argument `-fakeEngine YES`, in debug builds only: a release build runs the real engine whatever it is
    /// launched with
    nonisolated static var launchedWithFakeEngine: Bool {
        #if DEBUG
            UserDefaults.standard.bool(forKey: "fakeEngine")
        #else
            false
        #endif
    }

    /// The `UserDefaults` key that says this install has run with its engine started: a Bool, true once it has
    static let installRunKey = "installRun"

    /// The `UserDefaults` key that holds `lastPlayed`: Android's preference of the name
    static let lastPlayedKey = "lastProfile"
    /// The game last in front, by name, which the start screen offers first while none is open (`noteFront`). Android's
    /// is the one last opened, which another open beside it may have been left for since. Not the first of `profiles`:
    /// the engine puts one just added there too
    private(set) var lastPlayed: String? {
        didSet { if lastPlayed != oldValue { defaults.set(lastPlayed, forKey: Self.lastPlayedKey) } }
    }

    #if REMOTE_PLAY
        /// The game on the PC this device is paired with, kept while its screen comes and goes
        @ObservationIgnored private(set) lazy var remoteGame = RemoteGame(passwords: passwords, settings: settings) {
            [defaults] in defaults.bool(forKey: Self.installRunKey)
        }
    #endif

    /// The control's host must be set to the AppEngine before it opens a profile, or given it by `startEngine`, which
    /// start() calls.
    init(
        passwords: PasswordStore, control: any IEngineControl,
        settings: AppSettings, fonts: ConsoleFonts? = nil,
        notifications: any GameNotificationPosting = GameNotifications.shared,
        defaults: UserDefaults = .standard, startEngine: (@MainActor (any IEngineHost) -> Bool)? = nil,
        repositoryFetch: @escaping RepositoryFetch = PackageRepository.https,
        webPages: ScriptWebPageOpener = .shared
    ) {
        self.webPages = webPages
        self.passwords = passwords
        self.repositoryFetch = repositoryFetch
        self.control = control
        self.settings = settings
        self.fonts = fonts ?? ConsoleFonts(settings: settings)
        self.notifications = notifications
        quietFrontend = QuietFrontend(notifications: notifications)
        alerts = GameAlerts(
            games: openGames, poster: notifications,
            withText: { [settings] in settings[AppSetting.gameTextInNotifications] })
        self.defaults = defaults
        startSizes = StartSizesKeeper(defaults: defaults)
        self.startEngine = startEngine
        started = startEngine == nil
        running = startEngine == nil
        profiles = control.profiles()
        lastPlayed = defaults.string(forKey: Self.lastPlayedKey)
        fileRequests.answer = { [control] id, path in control.answerFilePick(id: id, path: path) }
    }

    /// Starts the real engine, which waits for Qt to start on its thread: the app calls it once its first frame is up,
    /// and the profiles fill in as it runs. Then, on this install's first run with the engine running, and with no
    /// profile, it forgets the passwords the Keychain kept from an earlier install (`PasswordStore.forgetAll`), which
    /// deleting the app leaves; `UserDefaults`, which it does not leave, says whether this install has run. Once only.
    func start() {
        if !started, let startEngine {
            running = startEngine(self)
            started = true
            if running {
                startSizes.give(to: control)
                onRunning(true)
            } else {
                // The bridge refuses a start only while another engine of this process runs, as Qt allows one
                Self.log.error("The engine waits for another engine to stop before it starts")
            }
        }
        guard started, !firstRunChecked else { return }
        firstRunChecked = true
        // The engine reads its profiles' folder as it is made, which start(host:) waits for: this is its whole list
        refresh()
        forgetAnEarlierInstallsPasswords()
    }

    private func forgetAnEarlierInstallsPasswords() {
        // An engine still waiting has listed no profile, which is not this install's first run: profilesChanged()
        // looks once it runs
        guard running, !defaults.bool(forKey: Self.installRunKey) else { return }
        // A Keychain still locked forgets nothing: the next launch tries again
        if profiles.isEmpty, !passwords.forgetAll() {
            Self.log.error("Could not forget an earlier install's passwords: trying again at the next launch")
            return
        }
        defaults.set(true, forKey: Self.installRunKey)
    }

    func refresh() {
        control.whenFree("profiles") { [weak self] in
            guard let self else { return }
            profiles = control.profiles()
        }
    }

    /// The games connected or connecting, by name: what keeps the app running while it is away (`BackgroundSession`)
    var gamesOnline: [String] {
        games.filter(\.online).map(\.name)
    }

    /// The games connected, by name
    var gamesConnected: [String] { games.filter(\.linked).map(\.name) }

    /// Told each time the engine tells of a game's connection, straight from its call, as `onGamesOnline`
    @ObservationIgnored var onConnection: () -> Void = {}

    /// Given `gamesOnline` now and as it changes, straight from the engine's calls: SwiftUI need not update a scene
    /// while the app is in the background, which is when this matters
    @ObservationIgnored var onGamesOnline: ([String]) -> Void = { _ in } {
        didSet { tellGamesOnline(force: true) }
    }
    @ObservationIgnored private var toldOnline: [String] = []

    /// Given each of the engine's answers to a save (its status `save`), saved or not, as it comes
    @ObservationIgnored var onSaveAnswered: () -> Void = {}

    /// Given `running` now and as the engine starts: `LiveEngineControl` drops the saves asked of an engine not
    /// running, and answers none
    @ObservationIgnored var onRunning: (Bool) -> Void = { _ in } {
        didSet { onRunning(running) }
    }

    private func tellGamesOnline(force: Bool = false) {
        guard force || gamesOnline != toldOnline else { return }
        toldOnline = gamesOnline
        onGamesOnline(toldOnline)
    }

    func game(_ name: String) -> GameSession? {
        games.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// An open game's connection as its banner and the switcher show it, through Mudlet's reconnecting and retrying;
    /// from its last status alone while it has no session here
    func connectionState(of open: OpenGame) -> ConnectionState {
        // The engine connects once it has loaded the profile, and says nothing of the connection until then
        if awaitsLoad(open.name) { return .connecting(target: nil) }
        return game(open.name)?.connectionState ?? ConnectionState(openGame: open)
    }

    /// The map file the engine loads or saves, of any game, as it does nothing else meanwhile: of two, the one under way,
    /// which the other waits for
    var mapFile: MapFileRun? {
        let busy = games.map(\.mapModel.files).filter(\.engineBusy)
        return busy.first { $0.progress != nil } ?? busy.first
    }

    /// The open games a switch by a swipe or a key goes past (`GameSides.around`): those a connect still loads, whose
    /// screen would wait for the load
    var loadingGames: Set<String> {
        Set(openGames.names.filter(awaitsLoad))
    }

    /// Whether a game the player asked for is still to be shown, once it has closed or loaded, unless they choose another
    var showsAnother: Bool {
        openings.values.contains { $0.frontsChosen == frontsChosen }
    }

    /// Whether the game is on its way out, when a connect waits to open it again
    func closes(_ name: String) -> Bool {
        closingHere.contains(name.lowercased()) || states[name.lowercased()] == .closing
    }

    /// Whether a connect to the game only shows it, connected again if its connection has ended
    func isOpen(_ name: String) -> Bool {
        game(name) != nil && !awaitsLoad(name) && !closes(name)
    }

    /// Whether a connect's open of the game waits for the engine to load it, after which it is shown: its screen,
    /// shown before, would wait for the load
    func awaitsLoad(_ name: String) -> Bool {
        openings[name.lowercased()]?.answerAwaited != nil
    }

    /// Saves the profile, and its password: a new one replaces the stored one, `forgetPassword` removes it, and nil
    /// leaves it as it is.
    func save(_ profile: Profile, password: String?, forgetPassword: Bool = false) throws {
        let added = !control.profiles().contains { $0.name.caseInsensitiveCompare(profile.name) == .orderedSame }
        try control.saveProfile(profile)
        // A game added here (no profile of this name in any case) is given the app's values where they differ from
        // Mudlet's as it first loads, as on Android. The mark is kept under the name as typed, as Android keeps it.
        if added { settings.setAwaitsDefaults(profile.name, true) }
        let kept: Bool
        if forgetPassword {
            kept = passwords.forget(profile.name)
        } else if let password, !password.isEmpty {
            kept = passwords.set(profile.name, password)
        } else {
            kept = true
        }
        refresh()
        if !kept { throw PasswordNotKept() }
        if forgetPassword || password?.isEmpty == false {
            givePasswordsToOpenGame(profile.name)
        }
    }

    func hasPassword(_ name: String, _ kind: PasswordStore.Kind = .game) -> Bool {
        (try? passwords.has(name, kind)) == true
    }

    /// Deletes the profile and forgets its passwords, command suggestions, pinned commands, the pad's diagonal
    /// directions, whether its offered map was decided and the packages whose interface it showed anyway, so a profile
    /// added again by that name is not given them.
    func delete(_ name: String) throws {
        // The passwords first: one left behind would be given to the next profile of the name, so the profile stays
        // till they go. Read first, to be put back if a forget or the engine's delete fails
        let gamePassword: String?
        let proxyPassword: String?
        do {
            gamePassword = try passwords.password(name)
            proxyPassword = try passwords.password(name, .proxy)
        } catch {
            throw PasswordNotKept()
        }
        func putBack() -> Bool {
            let game = gamePassword.map { passwords.set(name, $0) } ?? true
            let proxy = proxyPassword.map { passwords.set(name, $0, .proxy) } ?? true
            return game && proxy
        }
        guard passwords.forget(name), passwords.forget(name, .proxy) else {
            _ = putBack()
            throw PasswordNotKept()
        }
        do {
            try control.deleteProfile(name, onlyUnused: false)
        } catch {
            guard putBack() else { throw PasswordNotKept() }
            throw error
        }
        forgetKept(by: name)
    }

    /// Deletes, unasked, a profile named after one of the games `listed` that holds only its connection details, with no
    /// password stored: the desktop's Remove, as on Android. False for any other, or where the engine refuses, which a
    /// delete asked for then says.
    func deleteIfUnused(_ name: String, listed: [ListedGame]) -> Bool {
        let others = profiles.filter { $0.name.caseInsensitiveCompare(name) != .orderedSame }
            .map { ProfileAddress(name: $0.name, host: $0.host, port: $0.port) }
        // Not where another profile is the game too, by its address: the list would not offer it again
        guard ListedGames.stays(deleted: name, games: listed, profiles: others) != nil,
            // The engine's answer would wait for a profile it loads: the question then comes at once
            !loadsAny,
            // One that cannot be read may be there
            (try? passwords.has(name)) == false, (try? passwords.has(name, .proxy)) == false,
            (try? control.deleteProfile(name, onlyUnused: true)) != nil,
            !control.profiles().contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        else { return false }
        forgetKept(by: name)
        return true
    }

    /// What the app keeps by the name of a profile deleted, so that one added again by it starts as a new one does
    private func forgetKept(by name: String) {
        // A profile of this name made later, not in the app, as an import, must not be given the app's settings
        settings.setAwaitsDefaults(name, false)
        CommandSuggestions.forget(name)
        PadSettings.setDiagonals(true, game: name)
        MapAutoDownloadStore().forget(profile: name)
        PackageInterfacePreferences().forget(profile: name)
        ConsoleZooms.forget(name, in: UserDefaults.standard)
        if lastPlayed?.caseInsensitiveCompare(name) == .orderedSame { lastPlayed = nil }
        deleted = name
        refresh()
    }

    /// The start screen said what it had to of the last delete
    func forgetDeleted() {
        deleted = nil
    }

    /// Opens the profile beside the games open, with its stored passwords, and connects it; returns its game if it is
    /// open by the time this returns. Its game is `shown`, for `window`, once the engine has loaded it: the real engine
    /// tells profileOpened after this returns, and loads it after that, which a first load takes seconds to. A refusal
    /// the engine gives then is `lateRefusal`. The engine refuses a profile while it closes, so one closing is opened
    /// once it has closed. One open already comes to the front, and connects again if its connection has ended.
    @discardableResult
    func connect(_ name: String, from window: UUID? = nil) throws -> GameSession? {
        let key = name.lowercased()
        // A game closing, or a run the app closes unseen (profileOpened), which is no game
        if closes(name) {
            try checkRoom(for: name)
            frontsChosen += 1
            openings[key] = Opening(name: name, window: window, afterClose: true, frontsChosen: frontsChosen)
            return nil
        }
        // Opening already: shown for this window once loaded. Not brought to the front now, which would wait for the
        // load as every call into the engine does
        if awaitsLoad(name) {
            frontsChosen += 1
            openings[key]?.window = window
            openings[key]?.frontsChosen = frontsChosen
            return game(name)
        }
        if let existing = game(name) {
            // Open already: brought to the front, its passwords given when it opened
            setFront(existing.name)
            show(existing.name, window: window)
            // Said over the game, which is shown by then
            connectAgainOrSayWhy(existing.name, from: window)
            return existing
        }
        try checkRoom(for: name)
        openings[key] = Opening(name: name, window: window, afterClose: false)
        try open(name)
        return game(name)
    }

    /// Connects an open game whose connection has ended (`ConnectionState.takesConnect`) to its own address, as a tap to
    /// connect it asks. Not one still online whose last connect or disconnect the engine refused, which reads as failed.
    func connectAgain(_ name: String, from window: UUID?) throws {
        guard let game = game(name) else { return }
        // Not told of a connection yet: open offline, or restored, which the engine may be about to connect. Asked as an
        // open, which connects it unless that is so, and does not hold the app while the engine loads a profile
        guard isLoaded(name), game.statuses["connection"]?.isEmpty == false else {
            let key = name.lowercased()
            guard connectsAsked[key] == nil else { return }
            let passwords = try storedPasswords(name)
            connectsAsked[key] = false
            do {
                try control.openProfile(name, passwords: passwords, connect: true, alongside: true) {
                    [weak self] refusal in
                    guard let self else { return }
                    connectsAsked[key] = refusal == nil && loadsAny ? true : nil
                    if let refusal {
                        connectsRefused[key, default: 0] += 1
                        say(refusal, in: window)
                    }
                }
            } catch {
                connectsAsked[key] = nil
                throw error
            }
            return
        }
        guard !game.online, game.connectionState.takesConnect else { return }
        // Every call into the engine waits for the profile it loads
        guard !loadsAny else {
            connectsWaiting[name.lowercased()] = (window, game, game.playerActions)
            return
        }
        if passwordsUntaken.contains(name.lowercased()) {
            // Refused, as an open is, while the Keychain gives none
            _ = try storedPasswords(name)
            givePasswordsToOpenGame(name)
        }
        game.reconnect(to: profile(named: name))
    }

    /// Changes as a connect asked of the open game is refused late, once the player has been told that it is under way
    func connectRefusals(_ name: String) -> Int { connectsRefused[name.lowercased()] ?? 0 }

    /// Whether a connect asked of the open game waits for the engine, as while it loads another
    func connectWaits(_ name: String) -> Bool {
        let key = name.lowercased()
        if let answered = connectsAsked[key] { return !answered || game(name)?.statuses["connection"] == nil }
        // Not one the game was closed, or the player acted on it, since: `connectWaiting()` drops it
        return connectsWaiting[key].map { $0.game === game(name) && $0.actions == $0.game.playerActions } ?? false
    }

    private func connectAgainOrSayWhy(_ name: String, from window: UUID?) {
        do {
            try connectAgain(name, from: window)
        } catch {
            connectsRefused[name.lowercased(), default: 0] += 1
            say(error, in: window)
        }
    }

    private func say(_ refusal: any Error, in window: UUID?) {
        say(String(describing: refusal), in: window)
    }

    private func say(_ refusal: String, in window: UUID?) {
        lateRefusals.append(LateRefusal(text: refusal, window: window, serial: lateRefusals.count + 1))
    }

    /// Refuses a game where `OpenGames.most` others are open or opening, as Android's engine does. One closing makes
    /// room, though the engine may yet be refused the close, unless it is to open again once closed; those a restore has
    /// yet to open are not counted, as there
    func checkRoom(for name: String) throws(EngineRefusal) {
        let staying = openGames.names.filter { !closes($0) }.map { $0.lowercased() }
        let others = Set(staying).union(openings.keys).subtracting([name.lowercased()])
        guard others.count >= OpenGames.most else { return }
        throw EngineRefusal(String(localized: .gameOpenAnotherFull(OpenGames.most)))
    }

    // Without waiting for the engine's load, as connect() is called from the main actor: a profile's first load
    // installs Mudlet's default packages, seconds on a fast device and over a minute on CI's simulator, which would
    // hold the app still for as long
    private func open(_ name: String) throws {
        let key = name.lowercased()
        opensAsked += 1
        let asked = opensAsked
        let passwords: ProfilePasswords
        do {
            passwords = try storedPasswords(name)
        } catch {
            openings[key] = nil
            throw error
        }
        startSizes.give(to: control, for: openings[key]?.window)
        // The player's choice: a game whose load ends after it waits in the list, as the engine loads one profile at
        // a time and the screen of one shown would wait for this load
        let chosenBefore = frontsChosen
        frontsChosen += 1
        openings[key]?.answerAwaited = asked
        openings[key]?.frontsChosen = frontsChosen
        opensUnanswered += 1
        do {
            try control.openProfile(name, passwords: passwords, connect: true, alongside: true) {
                [weak self] refusal in
                self?.openAnswered(name, asked: asked, refusal: refusal)
            }
        } catch {
            opensUnanswered -= 1
            frontsChosen = chosenBefore
            openings[key] = nil
            throw error
        }
    }

    /// The engine's open is over: the game loaded, and shown for the connect, or refused
    private func openAnswered(_ name: String, asked: Int, refusal: EngineRefusal?) {
        let key = name.lowercased()
        opensUnanswered -= 1
        // Taken only by the open it was for: a close during the load drops it (profileClosed), and a connect after
        // that close makes one of its own
        if openings[key]?.answerAwaited == asked {
            if let refusal {
                let opening = openings.removeValue(forKey: key)
                // A refused connect is no choice of a game: one loading before it is still shown, unless chosen since
                if opening?.frontsChosen == frontsChosen {
                    frontsChosen -= 1
                }
                say(refusal, in: opening?.window)
            } else {
                switch states[key] {
                case .loaded:
                    showOpened(name)
                case .starting, .restoring:
                    // Its load waits for another profile's, and ends with its profileState loaded
                    openings[key]?.answered = true
                case nil:
                    // A run the engine had begun, as a restore's, which it left as it was: shown as it opens
                    openings[key]?.answerAwaited = nil
                case .closing:
                    openings[key] = nil
                }
            }
        }
        // Its open moved it to the top of the list
        refreshUnlessLoading()
    }

    /// Whether the engine loads a profile a connect opened: a call into it would wait for the load
    private var loading: Bool {
        opensUnanswered > 0
            || openings.contains { key, opening in
                opening.answered && (states[key] == .starting || states[key] == .restoring)
            }
    }

    // Asked again whether one loads once a map file is done: the list's read would wait for it
    private func refreshUnlessLoading() {
        control.whenFree("list") { [weak self] in
            guard let self, !loading else { return }
            refresh()
            connectWaiting()
        }
    }

    /// Whether the engine loads any profile, one it restores too
    var loadsAny: Bool {
        loading || states.values.contains { $0 == .starting || $0 == .restoring }
    }

    /// Connects the games that waited for the engine's loads, but for one the player has since closed, connected or
    /// disconnected
    private func connectWaiting() {
        control.whenFree("connects") { [weak self] in self?.connectWaitingNow() }
    }

    private func connectWaitingNow() {
        guard !loadsAny else { return }
        if connectsAsked.values.contains(true) { connectsAsked = connectsAsked.filter { !$0.value } }
        let waiting = connectsWaiting
        connectsWaiting = [:]
        for (name, asked) in waiting
        where !closes(name) && game(name) === asked.game && asked.game.playerActions == asked.actions {
            connectAgainOrSayWhy(name, from: asked.window)
        }
    }

    /// A connect's game, loaded: shown in the window that asked, unless the player has turned to another game during
    /// the load, when it waits in the list
    private func showOpened(_ name: String) {
        guard let opening = openings.removeValue(forKey: name.lowercased()), opening.frontsChosen == frontsChosen,
            let game = game(name)
        else { return }
        bringForward(game.name)
        show(game.name, window: opening.window)
    }

    private func show(_ name: String, window: UUID?) {
        shown = ShownGame(name: name, window: window, serial: (shown?.serial ?? 0) + 1)
    }

    /// Brings the open game to the front, in the switcher and in the engine; false when it is not open, or still
    /// loads for a connect, which shows it once loaded: its screen would wait for the load.
    @discardableResult
    func setFront(_ name: String) -> Bool {
        guard !awaitsLoad(name) else {
            // The player's last choice, as its connect was: shown once loaded
            frontsChosen += 1
            openings[name.lowercased()]?.frontsChosen = frontsChosen
            return false
        }
        guard bringForward(name) else { return false }
        frontsChosen += 1
        return true
    }

    /// As setFront, for the app's own reasons rather than the player's
    @discardableResult
    private func bringForward(_ name: String) -> Bool {
        guard openGames.setFront(name) else { return false }
        control.setFront(name)
        noteFront()
        return true
    }

    /// Keeps the game in front as the one last played; one still loading is not shown yet, and may never be
    private func noteFront() {
        if let front = openGames.front, !awaitsLoad(front) { lastPlayed = front }
    }

    /// Opens the profile beside the games open without connecting, as desktop's Offline, to work on its scripts,
    /// settings or map; one open already only comes to the front, connected or not. Returns its game, or nil for one
    /// a connect is loading, which that shows once loaded.
    @discardableResult
    func openOffline(_ name: String, from window: UUID? = nil) throws -> GameSession? {
        #if DEBUG
            // Its screen is the self-test's, from the list
            if isSelfTest(name) { throw EngineRefusal(String(localized: .selfTestOpenOffline)) }
        #endif
        if awaitsLoad(name) {
            // The player's choice, as a connect's: shown once loaded
            frontsChosen += 1
            openings[name.lowercased()]?.frontsChosen = frontsChosen
            return nil
        }
        if game(name) == nil {
            try checkRoom(for: name)
            startSizes.give(to: control, for: window)
            try control.openProfile(name, passwords: storedPasswords(name), connect: false, alongside: true)
        }
        // By the name it opened under: the switcher matches names exactly, and the one asked for may differ in case
        let front = game(name)?.name ?? name
        frontsChosen += 1
        control.setFront(front)
        openGames.setFront(front)
        noteFront()
        // Once a connect's load is over, which the read would wait for
        refreshUnlessLoading()
        return game(name)
    }

    /// The engine's names ignore case, as `game(_:)`'s lookup does.
    func profile(named name: String) -> Profile? {
        profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    // A Keychain that cannot be read is not one with no password: a profile that logs in would connect with none,
    // unsaid. One with no character to log in needs none. Each read is for a run, which has them as they are now.
    private func storedPasswords(_ name: String) throws -> ProfilePasswords {
        let logsIn = profile(named: name)?.login.isEmpty == false
        let gamePassword: String
        do {
            gamePassword = try passwords.password(name) ?? ""
        } catch {
            if logsIn { throw PasswordNotKept() }
            gamePassword = ""
        }
        passwordsUntaken.remove(name.lowercased())
        return ProfilePasswords(game: gamePassword, proxy: (try? passwords.password(name, .proxy)) ?? "")
    }

    /// Whether the game is open and done loading, when Mudlet answers for its settings
    func isLoaded(_ name: String) -> Bool {
        game(name) != nil && states[name.lowercased()] == .loaded
    }

    /// The game's proxy, or nil while the game is not loaded: Mudlet reads it only then, as desktop's profile
    /// preferences do.
    func proxy(for name: String) throws -> Proxy? {
        guard isLoaded(name), let game = game(name) else { return nil }
        return try game.engine.proxy()
    }

    /// Gives the loaded game the proxy, unless it is nil, and stores the proxy's password: a new one replaces the
    /// stored one, an empty one removes it, and nil leaves it as it is. The engine is given the password only as the
    /// game opens.
    func setProxy(_ proxy: Proxy?, for name: String, password: String?) throws {
        if let proxy {
            guard isLoaded(name), let game = game(name) else { throw GameNotLoaded() }
            try game.engine.setProxy(proxy)
        }
        if let password {
            guard passwords.set(name, password, .proxy) else { throw PasswordNotKept() }
            givePasswordsToOpenGame(name)
        }
    }

    /// The engine keeps the passwords an open game was given as it opened, and logs in with those as it connects
    /// again: the stored ones, changed, are given to it, as Android's editor gives them. A run the app has not been
    /// told of, or one closing, is given them later (`passwordsUntaken`): given now, to a run that may have ended
    /// unheard of, they would open a run of their own.
    private func givePasswordsToOpenGame(_ name: String) {
        let key = name.lowercased()
        guard game(name) != nil, !closingHere.contains(key), states[key] != .closing else {
            passwordsUntaken.insert(key)
            return
        }
        let stored: ProfilePasswords
        do {
            stored = try storedPasswords(name)
        } catch {
            Self.log.error(
                "The Keychain did not give an open game its new passwords: \(String(describing: error), privacy: .public)"
            )
            say(error, in: nil)
            return
        }
        // Counted first: the fake engine tells within the call, the real one after it
        givenUntold[key, default: 0] += 1
        do {
            try control.openProfile(name, passwords: stored, connect: false, alongside: true)
        } catch {
            // Refused a run on its way out (closing, or opening others in its place) before the app has heard: the
            // next run reads them, and this one, told of or running on, is given them
            givenUntold[key, default: 1] -= 1
            passwordsUntaken.insert(key)
            Self.log.info(
                "The engine refused an open game its new passwords: \(String(describing: error), privacy: .public)")
        }
    }

    func close(_ name: String) throws {
        let key = name.lowercased()
        // Not shown once loaded, as it closes then, unless the close is refused
        let loading = awaitsLoad(name) ? openings.removeValue(forKey: key) : nil
        // Before the engine's profileState closing, which comes later: a connect meanwhile would be refused
        closingHere.insert(key)
        do {
            try control.closeProfile(name)
        } catch {
            closingHere.remove(key)
            if let loading { openings[key] = loading }
            throw error
        }
        if loading != nil {
            refreshUnlessLoading()
        }
    }

    // MARK: IEngineHost

    func profileOpened(_ name: String, session: any IEngine, state: ProfileState, passwordGiven: Bool)
        -> any IFrontend
    {
        #if DEBUG
            // The self-test's profile shows on its own screen, not as a game
            if isSelfTest(name) {
                let frontend = SelfTestFrontend(selfTest: selfTest, notifications: notifications)
                selfTestSession = session
                selfTestFrontend = frontend
                selfTestOpens += 1
                if !selfTestShown {
                    // After this call returns, as the engine is still opening it; not if the player has opened the
                    // screen and connected again since
                    let open = selfTestOpens
                    Task {
                        // Tried again a while, as the engine refuses a close while it is still starting or restoring
                        for _ in 0..<10 {
                            guard open == self.selfTestOpens, !self.selfTestShown, self.selfTestSession != nil else {
                                return
                            }
                            do {
                                try self.control.closeProfile(name)
                                // Its open made it the engine's front; the game shown is again
                                if let front = self.openGames.front { self.control.setFront(front) }
                                return
                            } catch {
                                try? await Task.sleep(for: .seconds(1))
                            }
                        }
                    }
                }
                return frontend
            }
        #endif
        let key = name.lowercased()
        // Neither a game nor shown: closed again, as its restore was. One the engine will not close stays a game, as a
        // run the player cannot see would go on unseen
        if openedByPasswords.remove(key) != nil, openings[key] == nil {
            // Before the close, as close() does: a connect made before its profileClosed waits for it
            closingHere.insert(key)
            do {
                try control.closeProfile(name)
                return quietFrontend
            } catch {
                Self.log.error(
                    "The engine would not close a run the passwords opened: \(String(describing: error), privacy: .public)"
                )
                closingHere.remove(key)
            }
        }
        let game = GameSession(
            name: name, engine: session, app: settings, openGames: openGames, notifications: notifications,
            autoReconnect: { [weak self] in self?.profile(named: name)?.autoReconnect == true },
            repositoryFetch: repositoryFetch)
        game.onlineChanged = { [weak self] in self?.tellGamesOnline() }
        game.heard = heard
        game.frontSpeech = { [weak self] in
            guard let self, openGames.appActive, voiceOverRuns() else { return nil }
            return frontGameSpeech
        }
        game.connectionTold = { [weak self] in self?.onConnection() }
        game.settings.answersAtOnce = { [weak self] in self?.loadsAny == false }
        games.removeAll { $0.name == name }
        games.append(game)
        let front = openGames.front
        openGames.opened(name, state: state)
        // Not the front until loaded, as its screen is not shown until then: the front's is, in the engine too, whose
        // open made this one its front
        if awaitsLoad(name), let front {
            openGames.setFront(front)
            control.setFront(front)
        }
        noteFront()
        states[key] = state
        // A new run: any close of the profile has ended
        closingHere.remove(key)
        givenUntold[key] = nil
        var unread = false
        if awaitsLoad(name) {
            // Shown once loaded (openAnswered): the game's screen reads its settings from the engine as it appears,
            // which would wait for the load
        } else if let opening = openings.removeValue(forKey: key) {
            show(name, window: opening.window)
        } else {
            if !passwordGiven {
                unread = !givePasswords(name)
            }
            // The restore opens the profile that was in front first, then the others behind it; the self-test's is no
            // game, and its screen is the developers' own
            if state == .restoring, shown == nil, name.caseInsensitiveCompare(SelfTest.profile) != .orderedSame {
                show(name, window: nil)
            }
        }
        if passwordsUntaken.contains(key) {
            givePasswordsToOpenGame(name)
        }
        // After that, as it was just tried: a connect of the player's tries again
        if unread {
            passwordsUntaken.insert(key)
        }
        tellGamesOnline()
        onConnection()
        return game
    }

    /// A profile the app did not open, as one the engine restores after a kill, opens without the passwords the engine
    /// never keeps: the app gives it those it stores, as it starts, without connecting it. False when
    /// they could not be read.
    private func givePasswords(_ name: String) -> Bool {
        let stored: ProfilePasswords
        do {
            stored = try storedPasswords(name)
        } catch {
            // A Keychain locked as the engine restores: the game runs on without its password, which a connect would
            // have refused, so the player is told as a connect tells them
            Self.log.error(
                "The Keychain did not give a restored game its passwords: \(String(describing: error), privacy: .public)"
            )
            say(error, in: nil)
            return false
        }
        guard !stored.game.isEmpty || !stored.proxy.isEmpty else { return true }
        let key = name.lowercased()
        // Counted first: the fake engine tells within the call, the real one after it
        givenUntold[key, default: 0] += 1
        do {
            try control.openProfile(name, passwords: stored, connect: false, alongside: true)
        } catch {
            givenUntold[key, default: 1] -= 1
            Self.log.error(
                "The engine refused a restored game its passwords: \(String(describing: error), privacy: .public)")
            say(error, in: nil)
        }
        return true
    }

    func profileState(_ name: String, state: ProfileState) {
        let key = name.lowercased()
        let wasClosing = states[key] == .closing
        openGames.stateChanged(name, state: state)
        states[key] = state
        defer { connectWaiting() }
        if openings[key]?.answered == true, state == .loaded || state == .closing {
            // Shown once loaded; one closing instead has nothing to show
            if state == .loaded { showOpened(name) } else { openings[key] = nil }
            refreshUnlessLoading()
        }
        // Another state before the engine's closing is of a profile the app closes as it loads, which the engine closes
        // once loaded; after it, of a close the engine was refused (a script running): the profile runs on
        guard wasClosing, state != .closing else { return }
        closingHere.remove(key)
        if passwordsUntaken.contains(key), game(name) != nil {
            givePasswordsToOpenGame(name)
        }
        if let opening = openings[key], opening.afterClose, let game = game(name) {
            openings[key] = nil
            bringForward(game.name)
            show(game.name, window: opening.window)
            connectAgainOrSayWhy(game.name, from: opening.window)
        }
    }

    func profilePasswordGiven(_ name: String, given: Bool) {
        let key = name.lowercased()
        if let untold = givenUntold[key], untold > 0 {
            givenUntold[key] = untold - 1
        }
    }

    func profileClosed(_ name: String) {
        let key = name.lowercased()
        // A connect's game that closed as it loaded, as a start that failed, was never shown: its last word is said
        if awaitsLoad(name), let opening = openings[key], let why = game(name)?.statuses["profile"],
            why.hasPrefix("start failed")
        {
            say(why, in: opening.window)
        }
        games.removeAll { $0.name == name }
        // The self-test's too, which close() marks closing as it marks a game: left, a connect would wait for its close
        states[key] = nil
        connectsAsked[key] = nil
        defer { connectWaiting() }
        closingHere.remove(key)
        #if DEBUG
            // Never among the open games: it opened on its own screen
            // Told by its session, not by the profile as stored now, which the editor may have changed since it opened
            if selfTestSession != nil, name == SelfTest.profile, game(name) == nil {
                selfTestSession = nil
                selfTestFrontend = nil
                return
            }
        #endif
        // The engine answers passwords given to a run with profilePasswordGiven before that run's profileClosed: none
        // yet means the run had closed, and the engine opened a new one with them
        if (givenUntold.removeValue(forKey: key) ?? 0) > 0 {
            openedByPasswords.insert(key)
        }
        alerts.closed(name)
        if let next = openGames.closed(name) {
            control.setFront(next)
        }
        noteFront()
        tellGamesOnline()
        onConnection()
        guard let opening = openings[key] else { return }
        if opening.afterClose {
            openings[key]?.afterClose = false
            do {
                try open(opening.name)
            } catch {
                say(error, in: opening.window)
            }
        } else {
            // The run a connect opened closed before it was told of, or during its load
            openings[key] = nil
            refreshUnlessLoading()
        }
    }

    func profilesChanged() {
        // Not while the engine loads a profile the app opened, which the read would wait for: once it is done
        refreshUnlessLoading()
        // A started engine that waited tells this once it runs (LiveEngineControl), having told nothing before
        if started, !running {
            running = true
            startSizes.give(to: control)
            onRunning(true)
            forgetAnEarlierInstallsPasswords()
        }
    }
    func engineStatus(_ key: String, value: String) {
        #if DEBUG
            selfTest.engineStatus(key, value: value)
        #endif
        // A save the engine could not finish is told nowhere else, and the player's profiles are at stake
        if key == "save", value != "saved" {
            Self.log.error("The engine did not save: \(value, privacy: .private)")
        }
        if key == "save" { onSaveAnswered() }
        if key == EngineRestore.statusKey { restoreTold(value) }
    }

    // How the engine brings back the games a killed run had: a connection's part is the game's own banner's to tell, and
    // what is left is of games that are not there to tell it. Android has a line for each in the front game's text
    private func restoreTold(_ value: String) {
        let text: String
        switch EngineRestore.of(value) {
        case .gaveUp(let times, let minutes): text = String(localized: .restoreGaveUp(times, minutes))
        case .failed(let reason):
            // One is restored at a time, and closes once this is told
            let game = games.first { states[$0.name.lowercased()] == .restoring }
            text = game.map { String(localized: .restoreFailed($0.name, reason)) } ?? reason
        default: return
        }
        say(text, in: nil)
    }

    func controlFrontend() -> any IFrontend { quietFrontend }
    func clipboardText() -> String { ScriptClipboard.text() }
    func setClipboardText(_ text: String) { ScriptClipboard.setText(text) }
    func filePick(id: Int64, folder: Bool, title: String, location: String) {
        fileRequests.ask(id: id, folder: folder, title: title, location: location)
    }
    func filePickEnded(id: Int64) { fileRequests.drop(id: id) }
    func openWebPage(_ url: URL) -> Bool { webPages.open(url) }
    func speakForScripts(_ text: String) -> Bool {
        guard settings[AppSetting.scriptSpeechThroughScreenReader] else { return false }
        // The engine does not say whose script speaks. The one with a line of the same words still to be read, which is
        // then not read again; else the one in front, or another an iPad's window shows
        let front = openGames.front.flatMap(game)
        let likely = [games.first { $0.awaitsReading(text) }, front].compactMap(\.self)
        return (likely + games).contains { $0.scriptSpeech(text) }
    }
}

/// A game to show, each connect's its own, so a second connect to the game already shown shows it again. Only in
/// `window`, the window that asked, as each of an iPad's windows has a RootView of its own; in any, without one.
struct ShownGame: Equatable, ForAWindow {
    let name: String
    let window: UUID?
    let serial: Int
}

/// A refusal for `window` to show, or for any window without one; each its own, so the same refusal twice shows twice
struct LateRefusal: Equatable, ForAWindow {
    let text: String
    let window: UUID?
    let serial: Int
}

/// What the window that asked acts on, or every window where none asked
protocol ForAWindow {
    var window: UUID? { get }
}

extension ForAWindow {
    func isFor(window: UUID) -> Bool {
        self.window == nil || self.window == window
    }
}

/// A connect's profile, whose profileOpened is to show it: once its close has ended, if `afterClose`
private struct Opening {
    let name: String
    var window: UUID?
    var afterClose: Bool
    /// Which open asked of the engine it waits for the answer to (`AppEngine.opensAsked`), none before it is asked
    var answerAwaited: Int?
    /// `AppEngine.frontsChosen` as its open was asked
    var frontsChosen = 0
    /// The engine answered its open before the profile loaded, which it waited for another's to begin
    var answered = false
}

/// The Keychain did not take the password, let it be removed, or be read; the alerts show its description
struct PasswordNotKept: Error, CustomStringConvertible {
    var description: String { String(localized: .passwordNotKept) }
}

/// The game closed, or has yet to load, so Mudlet cannot change its settings
struct GameNotLoaded: Error {}

/// Where what the engine shows with no profile open goes, until the app shows it.
@MainActor
private class QuietFrontend: IFrontend {
    private let notifications: any GameNotificationPosting

    init(notifications: any GameNotificationPosting) {
        self.notifications = notifications
    }

    func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64) {}
    func lineUpdated(_ lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool) {}
    func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64) {}
    func cleared() {}

    // The engine's own tells, of no game: posted under an empty profile, as Android's with no profile
    func notify(title: String, text: String, expireMs: Int) {
        notifications.postTell(game: "", title: title, text: text, expireMs: expireMs)
    }
    func status(_ key: String, value: String) {}
    func hiddenInput(_ wanted: Bool) {}
    func history(_ lines: [String]) {}
    func commandLine(_ text: String) {}
    // Not said, as on Android: an announce() here comes from a profile not yet given its game, or one closed, and
    // without its game's name it would pass for the front game's
    func announce(_ text: String, assertive: Bool) {}
    func linksChanged(_ ids: [Int]) {}
    func attention(_ ms: Int) {}
    func moveTypedLine() {}
    func windows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) {}
    func windowText(_ window: String, text: WindowText) {}
    func mainArea(_ area: MainArea) {}
    func windowCommandLine(_ name: String, text: String) {}
    func buttonBars(_ bars: [ButtonBar]) {}
    func commands(_ commands: [AddonCommandInfo]) {}
    func keyBindings(_ bindings: [KeyBinding]) {}
    func map(_ frame: MapFrame?) {}
    func appMap(_ frame: MapFrame?) {}
    func mapDownload(_ download: MapDownload) {}
    func mapFile(_ file: MapFile) {}
    func sounds(_ sounds: Sounds) {}
    func packagesChanged() {}
    func packageInstalled(_ path: String, result: PackageInstallResult, error: String) {}
    func errorConsoleEntry(_ entry: ErrorConsoleEntry) {}
    func errorConsoleCleared() {}
    func secureOffer(_ offered: Bool) {}
    func certificateRefused(_ certificate: RefusedCertificate?) {}
    func scriptsStopped(_ stopped: Bool) {}
    func replayRecording(_ recording: Bool, file: String) {}
    func replay(_ replay: Replay) {}
}

#if DEBUG
    /// The self-test profile's frontend: its text and statuses for the self-test's screen, the rest dropped
    @MainActor
    private final class SelfTestFrontend: QuietFrontend {
        let selfTest: SelfTest

        init(selfTest: SelfTest, notifications: any GameNotificationPosting) {
            self.selfTest = selfTest
            super.init(notifications: notifications)
        }

        override func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64) {
            selfTest.line(text)
        }

        override func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64) {
            selfTest.tail(text)
        }

        override func cleared() {
            selfTest.cleared()
        }

        override func status(_ key: String, value: String) {
            selfTest.status(key, value: value)
        }

        // A tell from the self-test's game is the self-test's, not the player's: none is posted
        override func notify(title: String, text: String, expireMs: Int) {}
    }
#endif
