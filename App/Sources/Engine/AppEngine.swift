import Foundation
import MudletCore
import MudletCoreTesting
import OSLog
import Observation

/// The app's side of the engine: its profiles, the games open, and the passwords the engine does not keep. It is the
/// engine's IEngineHost, and gives each profile that opens a GameSession as its frontend.
@MainActor
@Observable
final class AppEngine: IEngineHost {
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Engine")
    let control: any IEngineControl
    private(set) var profiles: [Profile] = []
    /// The games open, in the order opened
    private(set) var games: [GameSession] = []
    /// The profile last deleted, by name, until the profile list is used (Android's `DeletedProfile`); kept while the
    /// player is elsewhere, as nothing outside the list uses it
    private(set) var deleted: String?
    /// The open games as the switcher shows them: which is in front, and what the others showed unseen
    let openGames = OpenGames(appActive: true)
    let passwords: PasswordStore
    /// The app's settings, the one copy every game's own settings fall back on until Mudlet gives them
    let settings: AppSettings
    /// The open games' states, by name in lower case: `openGames.games` changes with each line, which the editor
    /// reading it would be drawn again for
    private var states: [String: ProfileState] = [:]
    /// The "new game text" notifications, from what openGames counts while the app is away
    let alerts: GameAlerts
    /// What posts the notifications: the app's `GameNotifications`, or a test's record
    private let notifications: any GameNotificationPosting
    private let quietFrontend: QuietFrontend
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

    /// The engine the app runs: FakeEngineControl until the Engine lane's LiveEngine is there to take its place.
    static func make(profiles: [Profile] = []) -> AppEngine {
        let control = FakeEngineControl(host: nil, profiles: profiles)
        let engine = AppEngine(
            passwords: PasswordStore(items: KeychainSecrets()), control: control,
            settings: AppSettings(store: UserDefaults.standard))
        control.host = engine
        return engine
    }

    /// The control's host must be set to the AppEngine before it opens a profile.
    init(
        passwords: PasswordStore, control: any IEngineControl,
        settings: AppSettings, notifications: any GameNotificationPosting = GameNotifications.shared
    ) {
        self.passwords = passwords
        self.control = control
        self.settings = settings
        self.notifications = notifications
        quietFrontend = QuietFrontend(notifications: notifications)
        alerts = GameAlerts(
            games: openGames, poster: notifications,
            withText: { [settings] in settings[AppSetting.gameTextInNotifications] })
        profiles = control.profiles()
    }

    func refresh() {
        profiles = control.profiles()
    }

    /// The games connected or connecting, by name: what keeps the app running while it is away (`BackgroundSession`)
    var gamesOnline: [String] {
        games.filter(\.online).map(\.name)
    }

    /// Given `gamesOnline` now and as it changes, straight from the engine's calls: SwiftUI need not update a scene
    /// while the app is in the background, which is when this matters
    @ObservationIgnored var onGamesOnline: ([String]) -> Void = { _ in } {
        didSet { tellGamesOnline(force: true) }
    }
    @ObservationIgnored private var toldOnline: [String] = []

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
        game(open.name)?.connectionState ?? ConnectionState(openGame: open)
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
        // A profile of this name made later, not in the app, as an import, must not be given the app's settings
        settings.setAwaitsDefaults(name, false)
        CommandSuggestions.forget(name)
        PadSettings.setDiagonals(true, game: name)
        MapAutoDownloadStore().forget(profile: name)
        PackageInterfacePreferences().forget(profile: name)
        deleted = name
        refresh()
    }

    /// The profile list said what it had to of the last delete
    func forgetDeleted() {
        deleted = nil
    }

    /// Opens the profile beside the games open, with its stored passwords, and connects it; returns its game.
    @discardableResult
    func connect(_ name: String) throws -> GameSession? {
        // Open already: brought to the front by the name it opened under, which the switcher matches exactly; its
        // passwords were given when it opened
        if let open = game(name) {
            setFront(open.name)
            return open
        }
        try control.openProfile(name, passwords: storedPasswords(name), connect: true, alongside: true)
        // The engine may tell of the game only later, from its queue, and the open makes it the front all the same
        control.setFront(name)
        openGames.setFront(name)
        refresh()
        return game(name)
    }

    /// Brings the open game to the front, in the switcher and in the engine; false when it is not open.
    @discardableResult
    func setFront(_ name: String) -> Bool {
        guard openGames.setFront(name) else { return false }
        control.setFront(name)
        return true
    }

    /// Opens the profile beside the games open without connecting, as desktop's Offline, to work on its scripts,
    /// settings or map; one open already only comes to the front, connected or not. Returns its game.
    @discardableResult
    func openOffline(_ name: String) throws -> GameSession? {
        #if DEBUG
            // Its screen is the self-test's, from the list
            if isSelfTest(name) { throw EngineRefusal(String(localized: .selfTestOpenOffline)) }
        #endif
        if game(name) == nil {
            try control.openProfile(name, passwords: storedPasswords(name), connect: false, alongside: true)
        }
        // By the name it opened under: the switcher matches names exactly, and the one asked for may differ in case
        let front = game(name)?.name ?? name
        control.setFront(front)
        openGames.setFront(front)
        refresh()
        return game(name)
    }

    /// The engine's names ignore case, as `game(_:)`'s lookup does.
    func profile(named name: String) -> Profile? {
        profiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    // A Keychain that cannot be read is not one with no password: a profile that logs in would connect with none,
    // unsaid. One with no character to log in needs none
    private func storedPasswords(_ name: String) throws -> ProfilePasswords {
        let logsIn = profile(named: name)?.login.isEmpty == false
        let gamePassword: String
        do {
            gamePassword = try passwords.password(name) ?? ""
        } catch {
            if logsIn { throw PasswordNotKept() }
            gamePassword = ""
        }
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
        if let password, !passwords.set(name, password, .proxy) {
            throw PasswordNotKept()
        }
    }

    func close(_ name: String) throws {
        try control.closeProfile(name)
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
        let game = GameSession(
            name: name, engine: session, app: settings, openGames: openGames, notifications: notifications,
            autoReconnect: { [weak self] in self?.profile(named: name)?.autoReconnect == true })
        game.onlineChanged = { [weak self] in self?.tellGamesOnline() }
        games.removeAll { $0.name == name }
        games.append(game)
        openGames.opened(name, state: state)
        states[name.lowercased()] = state
        tellGamesOnline()
        return game
    }

    func profileState(_ name: String, state: ProfileState) {
        openGames.stateChanged(name, state: state)
        states[name.lowercased()] = state
    }

    func profilePasswordGiven(_ name: String, given: Bool) {}

    func profileClosed(_ name: String) {
        games.removeAll { $0.name == name }
        #if DEBUG
            // Never among the open games: it opened on its own screen
            // Told by its session, not by the profile as stored now, which the editor may have changed since it opened
            if selfTestSession != nil, name == SelfTest.profile, game(name) == nil {
                selfTestSession = nil
                selfTestFrontend = nil
                return
            }
        #endif
        states[name.lowercased()] = nil
        alerts.closed(name)
        if let next = openGames.closed(name) {
            control.setFront(next)
        }
        tellGamesOnline()
    }

    func profilesChanged() { refresh() }
    func engineStatus(_ key: String, value: String) {
        #if DEBUG
            selfTest.engineStatus(key, value: value)
        #endif
        // A save the engine could not finish is told nowhere else, and the player's profiles are at stake
        if key == "save", value != "saved" {
            Self.log.error("The engine did not save: \(value, privacy: .private)")
        }
    }
    func controlFrontend() -> any IFrontend { quietFrontend }
    func clipboardText() -> String { "" }
    func setClipboardText(_ text: String) {}
    func pickFile(folder: Bool, title: String, location: String) -> String { "" }
    func openWebPage(_ url: URL) -> Bool { false }
    func speakForScripts(_ text: String) -> Bool {
        for game in games where game.scriptSpeech(text) { return true }
        return false
    }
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
