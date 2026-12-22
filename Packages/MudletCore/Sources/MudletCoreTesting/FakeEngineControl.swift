import Foundation
import MudletCore

/// The whole engine without libmudlet: it keeps profiles in memory, and opens each as a FakeEngine playing game,
/// telling host as libmudlet's engine would
@MainActor
public final class FakeEngineControl: IEngineControl {
    public weak var host: (any IEngineHost)?
    public var game: FakeGame
    private var profileList: [Profile]
    /// The open profiles' sessions, by name, in the order opened
    public private(set) var open: [(name: String, engine: FakeEngine)] = []
    public private(set) var front = ""
    /// What the last profile opened, or given its passwords again, was given, as only openProfile gives a profile its
    /// passwords
    public private(set) var passwordsGiven = ProfilePasswords()
    /// What each openProfile throws while set, as the engine's refusal of a profile it cannot open
    public var openRefusal: EngineRefusal?
    /// How long a profile's load takes, between its profileOpened and its profileState loaded, within the open as
    /// libmudlet's: openProfile holds its caller that long, and openProfile(answered:) answers that much later. With
    /// none, it answers within the call.
    public var loadTime = Duration.zero
    /// openProfile(answered:) answers before a load that takes loadTime, as the engine does a profile whose load waits
    /// for another's
    public var answersBeforeLoad = false
    /// Whether the engine runs. While it does not, as `LiveEngineControl` before its engine runs, `setAppState` and
    /// `save` are dropped, and no save answered.
    public var running = true
    public private(set) var appState = (active: true, minimized: false)
    public private(set) var saves = 0
    /// The answer to the last save asked for
    private var answering: Task<Void, Never>?
    /// The profiles, by name in any case, that hold more than their connection details, which a delete with
    /// onlyUnused leaves: those opened, and those a test puts here
    public var usedProfiles: Set<String> = []
    /// The settings each game's engine starts with (its `configValues`), which it takes changes to; none by default
    public var settings: [String: Variant] = [:]
    public private(set) var startScreenSize = Size.zero
    public private(set) var startMainWindowSize = Size.zero
    public private(set) var startMainWindowDevice = MainWindowDevice()
    /// The id of the file pick a script waits on, and what each pick that ended returned to its script, by id
    public var pendingPick: Int64? { waitingPick?.id }
    public private(set) var pickAnswers: [Int64: String] = [:]
    private var lastPick: Int64 = 0
    /// The pick waiting, and the open profile whose script asked for it
    private var waitingPick: (id: Int64, profile: String)?

    public init(host: (any IEngineHost)?, profiles: [Profile] = [], game: FakeGame = .demo) {
        self.host = host
        self.profileList = profiles
        self.game = game
    }

    public func session(_ name: String) -> FakeEngine? {
        open.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.engine
    }

    private func index(of name: String) -> Int? {
        profileList.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func setAppState(active: Bool, minimized: Bool) {
        guard running else { return }
        let leftFront = appState.active && !active
        appState = (active, minimized)
        if leftFront {
            save()
        }
    }

    public func save() {
        guard running else { return }
        saves += 1
        // As MudletEngine: each call is answered once, in order, with no game open too, and later, as LiveEngineControl
        // hops to the main actor to tell it; but always saved. Each answer waits for the one before, as tasks need not
        // run in the order made.
        let before = answering
        answering = Task { [weak self] in
            await before?.value
            self?.host?.engineStatus("save", value: "saved")
        }
    }

    /// Returns once every save asked for so far has been answered
    public func savesAnswered() async {
        await answering?.value
    }

    public func profiles() -> [Profile] { profileList }

    public func saveProfile(_ profile: Profile) throws(EngineRefusal) {
        if let at = index(of: profile.name) {
            var saved = profile
            saved.name = profileList[at].name
            profileList.remove(at: at)
            profileList.insert(saved, at: 0)
            return
        }
        try EngineRefusal.check(Profile.newNameProblem(profile.name))
        profileList.insert(profile, at: 0)
    }

    public func deleteProfile(_ name: String, onlyUnused: Bool) throws(EngineRefusal) {
        guard let at = index(of: name) else { throw EngineRefusal("no profile \(name)") }
        if session(name) != nil {
            throw EngineRefusal("\(name) is open")
        }
        if onlyUnused, usedProfiles.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            return
        }
        profileList.remove(at: at)
    }

    public func openProfile(_ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool) throws(EngineRefusal) {
        guard let load = try begin(name, passwords: passwords, connect: connect, alongside: alongside) else { return }
        if loadTime > .zero {
            let (seconds, attoseconds) = loadTime.components
            Thread.sleep(forTimeInterval: Double(seconds) + Double(attoseconds) / 1e18)
        }
        load()
    }

    public func openProfile(
        _ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool,
        answered: @escaping @MainActor (EngineRefusal?) -> Void
    ) throws(EngineRefusal) {
        // The engine's refusals come to answered, as LiveEngineControl's do
        let load: (() -> Void)?
        do {
            load = try begin(name, passwords: passwords, connect: connect, alongside: alongside)
        } catch {
            answered(error)
            return
        }
        guard let load else {
            answered(nil)
            return
        }
        guard loadTime > .zero else {
            load()
            answered(nil)
            return
        }
        if answersBeforeLoad {
            answered(nil)
        }
        loads += 1
        Task { [loadTime, answersBeforeLoad] in
            try? await Task.sleep(for: loadTime)
            load()
            loads -= 1
            if loads == 0 {
                let due = afterLoads
                afterLoads = []
                for connect in due { connect() }
            }
            if !answersBeforeLoad {
                answered(nil)
            }
        }
    }

    /// The open up to its load, which it returns for a profile not open before, as profileOpened has been told
    private func begin(_ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool)
        throws(EngineRefusal) -> (() -> Void)?
    {
        if let openRefusal { throw openRefusal }
        guard let at = index(of: name) else { throw EngineRefusal("no profile \(name)") }
        let profile = profileList[at]
        let already = open.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        // As the engine: passwords alone for one open beside the others leave the list's order as it is
        if alongside, !connect, let already {
            openAgain(already, profile: profile, passwords: passwords, connect: false)
            return nil
        }
        if !alongside {
            for other in open.map(\.name) where other.caseInsensitiveCompare(name) != .orderedSame {
                try closeProfile(other)
                if session(other) != nil {
                    // As libmudlet's engine, a refused close drops the open it was for
                    return nil
                }
            }
        }
        profileList.remove(at: at)
        profileList.insert(profile, at: 0)
        if let already {
            openAgain(already, profile: profile, passwords: passwords, connect: connect)
            return nil
        }

        let engine = FakeEngine(game: game)
        engine.configValues = settings
        open.append((profile.name, engine))
        // Mudlet saves a profile it ran
        usedProfiles.insert(profile.name)
        passwordsGiven = passwords
        front = profile.name
        let frontend = host?.profileOpened(profile.name, session: engine, state: .starting, passwordGiven: !passwords.game.isEmpty)
        engine.frontend = frontend
        frontend?.status("profile", value: "\(profile.name) starting")
        return { [weak self] in
            // Not if closed while it loaded
            guard let self, self.session(profile.name) === engine else { return }
            self.host?.profileState(profile.name, state: .loaded)
            frontend?.status("profile", value: "\(profile.name) loaded")
            frontend?.history([])
            if connect {
                engine.connectTo(host: profile.host, port: profile.port, tls: profile.tls)
            }
        }
    }

    /// The start of an open profile fails, as MudletProfile::onStartFinished's: its last status says why, and it
    /// closes with no closing state and no "closed" status, so that why is what the host finds at profileClosed
    public func failStart(_ name: String, result: Int = 1, error: String) {
        guard let at = open.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        let (openName, engine) = open[at]
        engine.frontend?.status("profile", value: "start failed (\(result)): \(error)")
        open.remove(at: at)
        engine.frontend = nil
        host?.profileClosed(openName)
        if front == openName {
            front = open.last?.name ?? ""
        }
    }

    /// A profile opened while open keeps its session, as the engine's openAgain: its passwords are told to the host,
    /// and a connect connects it where it is not
    /// The loads that take loadTime under way, and the connects of open profiles that wait for them, as the engine's do
    private var loads = 0
    private var afterLoads: [() -> Void] = []

    private func openAgain(
        _ already: (name: String, engine: FakeEngine), profile: Profile, passwords: ProfilePasswords, connect: Bool
    ) {
        passwordsGiven = passwords
        host?.profilePasswordGiven(already.name, given: !passwords.game.isEmpty)
        guard connect else { return }
        let connects = {
            guard already.engine.connection == .disconnected else { return }
            already.engine.connectTo(host: profile.host, port: profile.port, tls: profile.tls)
        }
        if loads > 0 { afterLoads.append(connects) } else { connects() }
    }

    public func closeProfile(_ name: String) throws(EngineRefusal) {
        guard let at = open.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw EngineRefusal("\(name) is not open")
        }
        let (openName, engine) = open[at]
        host?.profileState(openName, state: .closing)
        if let waitingPick, waitingPick.profile.caseInsensitiveCompare(openName) == .orderedSame {
            // As libmudlet's engine: the close would delete the Lua state the script's wait returns into
            host?.profileState(openName, state: .loaded)
            engine.frontend?.status("profile", value: "\(openName) not closed: a script of it is running")
            return
        }
        engine.disconnectFromGame()
        engine.frontend?.status("profile", value: "\(openName) closed")
        open.remove(at: at)
        engine.frontend = nil
        host?.profileClosed(openName)
        if front == openName {
            front = open.last?.name ?? ""
        }
    }

    public func defaultSession() -> (any IEngine)? { nil }
    public func restorePending() -> Bool { false }

    public var isFree: Bool { true }
    public func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void) { call() }

    public func setFront(_ name: String) {
        if let shown = open.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            front = shown.name
        }
    }

    public func setStartScreenSize(columns: Int, rows: Int) {
        startScreenSize = Size(width: columns, height: rows)
    }

    public func setStartMainWindowSize(width: Int, height: Int) {
        startMainWindowSize = Size(width: width, height: height)
    }

    public func setStartMainWindowDevice(_ device: MainWindowDevice) {
        startMainWindowDevice = device
    }

    /// As LiveEngineControl.stop(): the profiles close and the pick waiting gets an empty path, with nothing told to
    /// the host, then or after
    public func stop() {
        if let pick = waitingPick {
            pickAnswers[pick.id] = ""
            waitingPick = nil
        }
        host = nil
        for (_, engine) in open {
            engine.disconnectFromGame()
            engine.frontend = nil
        }
        open.removeAll()
        front = ""
    }

    public func answerFilePick(id: Int64, path: String) {
        guard id == pendingPick else { return }
        waitingPick = nil
        pickAnswers[id] = path
    }

    /// A script's invokeFileDialog(), as libmudlet's engine asks the host for it, from the open profile named, whose
    /// close is refused while it waits: returns the request's id
    @discardableResult
    public func askForFile(
        profile: String = "", folder: Bool = false, title: String = "", location: String = ""
    ) -> Int64 {
        lastPick += 1
        if let older = pendingPick {
            pickAnswers[older] = ""
            host?.filePickEnded(id: older)
        }
        waitingPick = (lastPick, profile)
        host?.filePick(id: lastPick, folder: folder, title: title, location: location)
        return lastPick
    }
}
