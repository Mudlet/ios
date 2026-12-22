internal import CxxStdlib
import Dispatch
import Foundation
import MudletCore
internal import MudletBridge

#if canImport(os)
    import os
#endif

/// MudletCore's IEngineControl over the real engine: libmudlet on a thread of its own (Engine/host/EngineThread),
/// reached through the Qt-free bridge (Engine/bridge/MudletBridge.h). Each call waits for the engine's thread to make
/// it. What the engine tells comes on the engine's thread, is copied into Swift values there, and reaches the
/// IEngineHost and the IFrontends it returns on the main actor, in the order the engine told it. A script's host calls
/// that need an answer (clipboard, web pages, speech) reach the IEngineHost on the main actor while the script waits,
/// which they may answer with calls into the engine. A script's file pick is a request answered later with
/// answerFilePick(id:path:). One asked during a call of the main actor's, which waits for it, runs the main run loop
/// meanwhile and tells the host of it there, ahead of the events before it, which wait for the call to return; so
/// answer it from the picker's own callback, not from a Task that waits for the main actor.
///
/// One per process, as Qt allows one application: `stop()` it before making another. One started while another runs, as
/// when a stop asked inside a call to the engine waits for that call to return, starts once that one has stopped
/// (`isRunning`), and then tells its host `profilesChanged()`, as its profiles were none until then.
@MainActor
public final class LiveEngineControl: IEngineControl {
    // Set by start(host:), before which the engine runs nothing that tells the host
    private var host: (any IEngineHost)!
    private let configDir: String
    private let inbox: Inbox
    private var engine: OpaquePointer?
    private var sessions: [String: LiveEngine] = [:]
    private var frontends: [String: any IFrontend] = [:]
    private var idle: LiveEngine?
    private var stopped = false
    /// What was asked of the engine without waiting and is not yet answered (an open, a map file), by the ids the
    /// bridge was given
    private var awaited: [Int64: @MainActor (EngineRefusal?) -> Void] = [:]
    private var lastAwaited: Int64 = 0
    /// How many map files the engine has or is to have, while which any call would wait for them
    private var mapFiles = 0
    /// What whenFree was given meanwhile, in the order asked
    private var waitingForFree: [(key: String, call: @MainActor () -> Void)] = []
    /// The file pick a call of the main actor's waits for, since when, and when that wait was last logged
    private var awaitedPick: (id: Int64, since: Date, logged: Date)?

    /// How long a script's host request (clipboard, web page, speech) waits for the host to take it up before the
    /// script gets the answer for none. A file pick waits with no limit.
    public static let hostRequestTimeout = TimeInterval(mudlet_bridge.hostRequestTimeoutMs()) / 1000

    /// The controls started while another engine ran, in the order started, to start once it has stopped
    private static var waiting: [WeakControl] = []

    /// The engine, not yet started: the app makes its host with this control, then starts it with start(host:).
    /// configDir empty keeps its files where the app's are (QStandardPaths::AppDataLocation); tests give one of their
    /// own.
    public init(configDir: String = "") {
        self.configDir = configDir
        inbox = Inbox()
    }

    /// As init(configDir:), then start(host:)
    public convenience init(host: any IEngineHost, configDir: String = "") {
        self.init(configDir: configDir)
        start(host: host)
    }

    /// Starts the engine, which tells host what happens from then on, or once the one before it has stopped. Once
    /// only: a stopped engine is not started again, as Qt allows one application in a process.
    public func start(host: any IEngineHost) {
        guard self.host == nil, !stopped else { return }
        self.host = host
        begin()
    }

    private func begin() {
        inbox.control = self
        let context = Unmanaged.passUnretained(inbox).toOpaque()
        engine = mudlet_bridge.start(std.string(configDir), bridgeSink, bridgeServer, context)
        if engine == nil {
            Self.waiting.append(WeakControl(self))
        }
    }

    /// Saves and closes the open profiles, then stops Qt and its thread. Events still on their way to the main actor
    /// are dropped, and the host is told nothing after it: a file pick still waiting returns "" to its script, with no
    /// filePickEnded(id:), and an answerFilePick(id:path:) after it is ignored. One not started yet, or still waiting
    /// to start, neither starts nor tells its host anything from then on.
    public func stop() {
        stopped = true
        Self.waiting.removeAll { $0.control == nil || $0.control === self }
        inbox.control = nil
        // The engine tells none of them from here on; told once it no longer runs, so what they call is refused at once
        let unanswered = awaited
        awaited.removeAll()
        defer {
            for answered in unanswered.values { answered(EngineRefusal("the engine has stopped")) }
        }
        guard let engine else { return }
        mudlet_bridge.stop(engine, engineStopped, nil)
        self.engine = nil
        sessions.removeAll()
        frontends.removeAll()
        idle = nil
    }

    fileprivate static func startWaiting() {
        let waiting = Self.waiting.compactMap(\.control)
        Self.waiting.removeAll()
        for control in waiting {
            control.begin()
            if control.engine != nil {
                control.host.profilesChanged()
            }
        }
    }

    isolated deinit {
        stop()
    }

    /// The bridge's mudlet_bridge::Engine, while it runs
    var running: OpaquePointer? {
        engine
    }

    /// Whether the engine runs: not once stopped, nor while it waits for another to stop
    public var isRunning: Bool {
        engine != nil
    }

    // MARK: IEngineControl

    public func setAppState(active: Bool, minimized: Bool) {
        guard let running else { return }
        mudlet_bridge.setAppState(running, active, minimized)
    }

    public func save() {
        guard let running else { return }
        mudlet_bridge.save(running)
    }

    public func profiles() -> [Profile] {
        guard let running else { return [] }
        return mudlet_bridge.profiles(running).map {
            Profile(name: String($0.name), host: String($0.host), port: Int($0.port), tls: $0.tls,
                    login: String($0.login), autoReconnect: $0.autoReconnect)
        }
    }

    public func saveProfile(_ profile: Profile) throws(EngineRefusal) {
        var saved = mudlet_bridge.Profile()
        saved.name = std.string(profile.name)
        saved.host = std.string(profile.host)
        saved.port = Int32(clamping: profile.port)
        saved.tls = profile.tls
        saved.login = std.string(profile.login)
        saved.autoReconnect = profile.autoReconnect
        try refuse(running.map { mudlet_bridge.saveProfile($0, saved) })
    }

    public func deleteProfile(_ name: String, onlyUnused: Bool) throws(EngineRefusal) {
        try refuse(running.map { mudlet_bridge.deleteProfile($0, std.string(name), onlyUnused) })
    }

    public func openProfile(_ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool) throws(EngineRefusal) {
        try refuse(running.map {
            mudlet_bridge.openProfile($0, std.string(name), std.string(passwords.game), std.string(passwords.proxy),
                                      connect, alongside)
        })
    }

    public func openProfile(
        _ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool,
        answered: @escaping @MainActor (EngineRefusal?) -> Void
    ) throws(EngineRefusal) {
        guard let running else {
            try refuse(nil)
            return
        }
        mudlet_bridge.openProfileLater(running, keep(answered), std.string(name), std.string(passwords.game),
                                       std.string(passwords.proxy), connect, alongside)
    }

    /// As keep(_:), for a map file, while which whenFree(_:_:) waits
    func keepMapFile(_ answered: @escaping @MainActor (EngineRefusal?) -> Void) -> Int64 {
        mapFiles += 1
        return keep { [weak self] refusal in
            // Said to be over before what waited for it, which may take a while
            answered(refusal)
            self?.mapFileDone()
        }
    }

    private func mapFileDone() {
        mapFiles -= 1
        // One at a time: a call may run the main loop, as a script's dialog does, and a newer one of a key that waits
        // then takes its place, or a map file begin
        while isFree, !waitingForFree.isEmpty { waitingForFree.removeFirst().call() }
    }

    public var isFree: Bool { mapFiles == 0 }

    public func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void) {
        waitingForFree.removeAll { $0.key == key }
        guard !isFree else { return call() }
        waitingForFree.append((key, call))
    }

    /// Keeps answered for the bridge's answered event of the id it returns, or for the engine's stop
    func keep(_ answered: @escaping @MainActor (EngineRefusal?) -> Void) -> Int64 {
        lastAwaited += 1
        awaited[lastAwaited] = answered
        return lastAwaited
    }

    public func closeProfile(_ name: String) throws(EngineRefusal) {
        try refuse(running.map { mudlet_bridge.closeProfile($0, std.string(name)) })
    }

    /// The bridge's session named by no profile: the engine finds at each call which of its profiles has the role
    public func defaultSession() -> (any IEngine)? {
        guard running != nil else { return nil }
        if idle == nil {
            idle = LiveEngine(control: self, profile: "")
        }
        return idle
    }

    public func restorePending() -> Bool {
        guard let running else { return false }
        return mudlet_bridge.restorePending(running)
    }

    public func setFront(_ name: String) {
        guard let running else { return }
        mudlet_bridge.setFront(running, std.string(name))
    }

    public func setStartScreenSize(columns: Int, rows: Int) {
        guard let running else { return }
        mudlet_bridge.setStartScreenSize(running, Int32(clamping: columns), Int32(clamping: rows))
    }

    public func setStartMainWindowSize(width: Int, height: Int) {
        guard let running else { return }
        mudlet_bridge.setStartMainWindowSize(running, Int32(clamping: width), Int32(clamping: height))
    }

    public func setStartMainWindowDevice(_ device: MainWindowDevice) {
        guard let running else { return }
        mudlet_bridge.setStartMainWindowDevice(running, mudlet_bridge.MainWindowDevice(device))
    }

    public func answerFilePick(id: Int64, path: String) {
        guard let running else { return }
        mudlet_bridge.answerFilePick(running, id, std.string(path))
    }

    // MARK: What the engine tells

    fileprivate func handle(_ event: BridgedEvent) {
        switch event.kind {
        case .profileOpened:
            let session = sessions[event.profile] ?? LiveEngine(control: self, profile: event.profile)
            sessions[event.profile] = session
            frontends[event.profile] = host.profileOpened(event.profile, session: session, state: event.state,
                                                          passwordGiven: event.flag)
        case .profileState:
            host.profileState(event.profile, state: event.state)
        case .profilePasswordGiven:
            host.profilePasswordGiven(event.profile, given: event.flag)
        case .profileClosed:
            host.profileClosed(event.profile)
            sessions[event.profile] = nil
            frontends[event.profile] = nil
        case .profilesChanged:
            host.profilesChanged()
        case .engineStatus:
            host.engineStatus(event.key, value: event.text)
        case .hostRequest:
            guard let running else { return }
            mudlet_bridge.serveHost(running)
        case .filePick:
            host.filePick(id: event.number, folder: event.flag, title: event.text, location: event.key)
        case .filePickEnded:
            host.filePickEnded(id: event.number)
        case .answered:
            awaited.removeValue(forKey: event.number)?(event.text.isEmpty ? nil : EngineRefusal(event.text))
        case .frontend(let call):
            guard let frontend = event.profile.isEmpty ? host.controlFrontend() : frontends[event.profile] else {
                return
            }
            call.make(on: frontend, event)
        }
    }

    fileprivate func answer(_ request: HostRequest) -> HostRequest.Answer {
        switch request.kind {
        case .clipboardText:
            return .init(text: host.clipboardText())
        case .setClipboardText:
            host.setClipboardText(request.text)
            return .init()
        case .awaitFilePick:
            // The call may have been made from a block of the main queue, which runs no other block until it returns,
            // so the pick's event is delivered here rather than through the main queue. Only picks, and the ends of
            // those a newer one replaced, are delivered: the call may come from the handling of an event (a
            // profileOpened whose frontend is not yet kept), and the events queued after it would run out of order or
            // find no frontend. When the call came from a timer or a control's action instead, the run loop below also
            // runs the main queue's blocks, so the inbox holds back all but the picks and their ends until the call
            // returns, whoever asks it to deliver.
            noteAwaiting(request.number)
            inbox.awaitingPick += 1
            inbox.deliverFilePicks()
            if !RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) {
                // A run loop with nothing to run returns at once
                Thread.sleep(forTimeInterval: 0.05)
            }
            inbox.awaitingPick -= 1
            inbox.deliverLater()
            return .init()
        case .openWebPage:
            return .init(flag: URL(string: request.text).map { host.openWebPage($0) } ?? false)
        case .speakForScripts:
            return .init(flag: host.speakForScripts(request.text))
        @unknown default:
            return .init()
        }
    }

    /// Logs a call that has waited 30 s for a file pick's answer, and again every 30 s. The player may still be in the
    /// picker; or the picker sent its answer through the main queue or a main-actor Task, which cannot arrive while the
    /// call that waits for it was made from a block of the main queue
    private func noteAwaiting(_ id: Int64) {
        let now = Date()
        guard let awaited = awaitedPick, awaited.id == id else {
            awaitedPick = (id, now, now)
            return
        }
        guard now.timeIntervalSince(awaited.logged) >= 30 else { return }
        awaitedPick?.logged = now
        let waited = Int(now.timeIntervalSince(awaited.since))
        logWarning(
            "A call into the engine has waited \(waited) s for the answer to file pick \(id): the player may still be "
                + "picking, or the answer was sent through the main queue or a main-actor Task, which delivers it "
                + "only after the call returns")
    }

    private func refuse(_ refusal: std.string?) throws(EngineRefusal) {
        guard let refusal else {
            let waits = Self.waiting.contains { $0.control === self }
            throw EngineRefusal(waits ? "the engine waits for the last one to stop" : "the engine has stopped")
        }
        try EngineRefusal.check(String(refusal))
    }
}

private struct WeakControl {
    weak var control: LiveEngineControl?

    init(_ control: LiveEngineControl) {
        self.control = control
    }
}

// In the call that stopped the engine, which may still be unwinding: the controls waiting start once it has returned
private let engineStopped: mudlet_bridge.Stopped = { _ in
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            LiveEngineControl.startWaiting()
        }
    }
}

/// Where the engine's thread leaves events for the main actor. The engine holds it unretained, so it lives as long as
/// the LiveEngineControl, which stops the engine before it goes.
private final class Inbox: @unchecked Sendable {
    @MainActor weak var control: LiveEngineControl?
    /// While above 0, a pick is awaited in a call of the main actor's: only picks and their ends are delivered
    @MainActor var awaitingPick = 0
    private let lock = NSLock()
    // Under lock: the engine's thread adds, the main actor takes from head, and picks out the file picks and their
    // ends from anywhere after it
    private var waiting: [BridgedEvent] = []
    private var head = 0

    nonisolated func receive(_ event: BridgedEvent) {
        lock.withLock {
            waiting.append(event)
        }
        deliverLater()
    }

    nonisolated func deliverLater() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.deliver()
            }
        }
    }

    /// Hands the events waiting to the control, oldest first, one at a time, as one may wait in a call that delivers
    /// the next. control is weak, and nil once the control has stopped, so they are then dropped.
    @MainActor
    func deliver() {
        guard awaitingPick == 0 else {
            deliverFilePicks()
            return
        }
        while let event = next() {
            control?.handle(event)
        }
    }

    /// Hands the file picks waiting, and their ends, to the control, leaving the other events waiting in order
    @MainActor
    func deliverFilePicks() {
        while let event = nextFilePick() {
            control?.handle(event)
        }
    }

    private func nextFilePick() -> BridgedEvent? {
        lock.withLock {
            waiting[head...].firstIndex(where: {
                switch $0.kind {
                case .filePick, .filePickEnded: true
                default: false
                }
            }).map(take)
        }
    }

    private func next() -> BridgedEvent? {
        lock.withLock {
            head < waiting.count ? take(head) : nil
        }
    }

    /// Under lock: removes and returns the event at index at, which is head or after it
    private func take(_ at: Int) -> BridgedEvent {
        let event = waiting[at]
        if at == head {
            head += 1
        } else {
            waiting.remove(at: at)
        }
        if head == waiting.count {
            waiting.removeAll(keepingCapacity: true)
            head = 0
        }
        return event
    }
}

/// A mudlet_bridge::HostRequest in Swift values, and its answer
private struct HostRequest {
    struct Answer: Sendable {
        var text = ""
        var flag = false
    }

    var kind: mudlet_bridge.HostRequest.Kind
    var text: String
    var number: Int64
    var flag: Bool

    init(_ request: mudlet_bridge.HostRequest) {
        kind = request.kind
        text = String(request.text)
        number = request.number
        flag = request.flag
    }
}

// On the thread that started the engine, the main thread, as the bridge answers only there: while the main actor waits
// in a call into the engine, or at serveHost()
private let bridgeServer: mudlet_bridge.HostServer = { context, request, answer in
    guard let context, let request, let answer else { return }
    let inbox = Unmanaged<Inbox>.fromOpaque(context).takeUnretainedValue()
    let asked = HostRequest(request.pointee)
    let given = MainActor.assumeIsolated {
        inbox.control?.answer(asked) ?? HostRequest.Answer()
    }
    answer.pointee.text = std.string(given.text)
    answer.pointee.flag = given.flag
}

// On the engine's thread: copies the event out of the C++ before the engine goes on
private let bridgeSink: mudlet_bridge.EventSink = { context, event in
    guard let context, let event else { return }
    Unmanaged<Inbox>.fromOpaque(context).takeUnretainedValue().receive(BridgedEvent(event.pointee))
}

private func logWarning(_ message: String) {
    #if canImport(os)
        Logger(subsystem: "org.mudlet.mudlet", category: "engine").warning("\(message, privacy: .public)")
    #else
        FileHandle.standardError.write(Data("MudletEngine: \(message)\n".utf8))
    #endif
}
