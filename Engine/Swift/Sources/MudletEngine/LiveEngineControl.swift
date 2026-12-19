internal import CxxStdlib
import Dispatch
import Foundation
import MudletCore
internal import MudletBridge

/// MudletCore's IEngineControl over the real engine: libmudlet on a thread of its own (Engine/host/EngineThread),
/// reached through the Qt-free bridge (Engine/bridge/MudletBridge.h). Each call waits for the engine's thread to make
/// it. What the engine tells comes on the engine's thread, is copied into Swift values there, and reaches the
/// IEngineHost and the IFrontends it returns on the main actor, in the order the engine told it. A script's host calls
/// that need an answer (clipboard, file picker, web pages, speech) reach the IEngineHost on the main actor while the
/// script waits, which they may answer with calls into the engine.
///
/// One per process, as Qt allows one application: `stop()` it before making another.
@MainActor
public final class LiveEngineControl: IEngineControl {
    private let host: any IEngineHost
    private let inbox: Inbox
    private var engine: OpaquePointer?
    private var sessions: [String: LiveEngine] = [:]
    private var frontends: [String: any IFrontend] = [:]
    private var idle: LiveEngine?

    /// Starts the engine. configDir empty keeps its files where the app's are (QStandardPaths::AppDataLocation);
    /// tests give one of their own.
    public init(host: any IEngineHost, configDir: String = "") {
        self.host = host
        inbox = Inbox()
        inbox.control = self
        let context = Unmanaged.passUnretained(inbox).toOpaque()
        engine = mudlet_bridge.start(std.string(configDir), bridgeSink, bridgeServer, context)
    }

    /// Saves and closes the open profiles, then stops Qt and its thread. Events still on their way to the main actor
    /// are dropped.
    public func stop() {
        guard let engine else { return }
        inbox.control = nil
        mudlet_bridge.stop(engine)
        self.engine = nil
        sessions.removeAll()
        frontends.removeAll()
        idle = nil
    }

    isolated deinit {
        stop()
    }

    /// The bridge's mudlet_bridge::Engine, while it runs
    var running: OpaquePointer? {
        engine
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
        case .pickFile:
            return .init(text: host.pickFile(folder: request.flag, title: request.text, location: request.location))
        case .openWebPage:
            return .init(flag: URL(string: request.text).map { host.openWebPage($0) } ?? false)
        case .speakForScripts:
            return .init(flag: host.speakForScripts(request.text))
        @unknown default:
            return .init()
        }
    }

    private func refuse(_ refusal: std.string?) throws(EngineRefusal) {
        guard let refusal else {
            throw EngineRefusal("the engine has stopped")
        }
        try EngineRefusal.check(String(refusal))
    }
}

/// Where the engine's thread leaves events for the main actor. The engine holds it unretained, so it lives as long as
/// the LiveEngineControl, which stops the engine before it goes.
private final class Inbox: Sendable {
    @MainActor weak var control: LiveEngineControl?

    nonisolated func receive(_ event: BridgedEvent) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.control?.handle(event)
            }
        }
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
    var location: String
    var flag: Bool

    init(_ request: mudlet_bridge.HostRequest) {
        kind = request.kind
        text = String(request.text)
        location = String(request.location)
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
