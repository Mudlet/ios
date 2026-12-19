import MudletCore
import Observation

/// One line of the main console as the engine sent it.
struct ConsoleLine: Identifiable, Hashable, Sendable {
    let id: Int
    var text: String
    var runs: [ColorRun]
    var isPrompt: Bool
    var lineId: Int64
}

/// What one open profile shows, as the engine tells it through IFrontend; the game screen draws it. What the app
/// does not show yet is taken and dropped, so the engine's calls never fail.
@MainActor
@Observable
final class GameSession: IFrontend {
    let name: String
    let engine: any IEngine
    private(set) var lines: [ConsoleLine] = []
    /// How many lines the session has added, each one's `id` its place among them
    private(set) var linesAdded = 0
    /// How many times a script has cleared the main console, so a search over it starts again
    private(set) var clears = 0
    private(set) var tailLine: ConsoleLine?
    private(set) var statuses: [String: String] = [:]
    private(set) var hidesInput = false
    private(set) var historyLines: [String] = []
    private(set) var connection = Connection.disconnected
    // For the input line and the game screen's extras (App/Sources/Input, GameExtras)
    private(set) var sounds = Sounds()
    private(set) var scriptsStopped = false
    private(set) var recording = false
    /// The replay last saved, as the engine names it in the profile's log folder; empty before one
    private(set) var savedReplay = ""
    private(set) var replay = Replay()
    private(set) var keyBindings: Set<KeyBinding> = []
    /// A script's sendCmdLine or a link's prompt: the line it puts on the input line, until shown
    var commandLineRequest: String?
    /// Called with each line of the game's text, for the command suggestions
    var onLine: ((String) -> Void)?
    private(set) var banner: ConnectionBanner?
    /// The game offers its secure port, for the player to take or decline
    private(set) var secureOffered = false
    /// The certificate a secure connection was refused for, while the player has not answered for it
    private(set) var refusedCertificate: RefusedCertificate?
    /// The one the player put away unanswered: not asked again until another refusal, as on Android
    private var dismissedCertificate: RefusedCertificate?
    /// Set by the player's Disconnect, so the connection ending then is no drop
    private var playerDisconnected = false
    /// What VoiceOver is to say of the game's new text: set while the game screen shows, and VoiceOver runs
    var announcer: ((String) -> Void)?
    private var unannounced: [String] = []
    private var announcing: Task<Void, Never>?

    init(name: String, engine: any IEngine) {
        self.name = name
        self.engine = engine
    }

    /// The player's answer to the secure port's offer: yes moves the game there and connects securely, no connects
    /// again where it was and asks no more, both as desktop Mudlet does. Throws why the engine did not take it.
    func answerSecureOffer(_ accept: Bool) throws {
        secureOffered = false
        try engine.answerSecureOffer(accept)
    }

    /// The certificate question put away unanswered: nothing is accepted
    func dismissCertificate() {
        dismissedCertificate = refusedCertificate
        refusedCertificate = nil
    }

    /// "Accept and connect": turns on the game's setting for each of the certificate's errors, as its Security settings
    /// would, and connects again. Only for a certificate those settings let through (`RefusedCertificate.switches`).
    func acceptCertificate(reconnectingTo profile: Profile?) throws {
        guard let certificate = refusedCertificate else { return }
        let keys = certificate.switches.map(\.key)
        let values = Dictionary(uniqueKeysWithValues: keys.map { ($0, Variant.bool(true)) })
        refusedCertificate = nil
        let refused = try engine.setSettings(values)
        if let reason = refused.values.first { throw EngineRefusal(reason) }
        reconnect(to: profile)
    }

    /// The player's Disconnect: the connection ends with no banner
    func disconnect() {
        playerDisconnected = true
        engine.disconnectFromGame()
    }

    /// Reconnect and Try again: connects to the profile's address again
    func reconnect(to profile: Profile?) {
        playerDisconnected = false
        banner = nil
        guard let profile else { return }
        engine.connectTo(host: profile.host, port: profile.port, tls: profile.tls)
    }

    func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64) {
        tailLine = nil
        lines.append(ConsoleLine(id: linesAdded, text: text, runs: runs, isPrompt: isPrompt, lineId: lineId))
        linesAdded += 1
        onLine?(text)
        speak(text)
    }

    /// VoiceOver says the game's new text a moment after it stops coming, as one announcement, so a burst of lines
    /// is not cut off line by line.
    private func speak(_ text: String) {
        guard announcer != nil, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        unannounced.append(text)
        announcing?.cancel()
        announcing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, !self.unannounced.isEmpty else { return }
            self.announcer?(self.unannounced.joined(separator: "\n"))
            self.unannounced.removeAll()
        }
    }

    func lineUpdated(_ lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool) {
        guard lineId != 0, let at = lines.lastIndex(where: { $0.lineId == lineId }) else { return }
        if deleted {
            lines.remove(at: at)
        } else {
            lines[at].text = text
            lines[at].runs = runs
            lines[at].isPrompt = isPrompt
        }
    }

    func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64) {
        tailLine = text.isEmpty ? nil : ConsoleLine(id: -1, text: text, runs: runs, isPrompt: isPrompt, lineId: 0)
    }

    func cleared() {
        lines.removeAll()
        tailLine = nil
        clears += 1
    }

    func status(_ key: String, value: String) {
        statuses[key] = value
        if key == "connection" {
            let new = Connection(status: value)
            banner = ConnectionBanner.after(
                connection, new, shown: banner, playerDisconnected: playerDisconnected)
            if case .connecting = new { playerDisconnected = false }
            connection = new
        }
    }
    func hiddenInput(_ wanted: Bool) { hidesInput = wanted }
    func history(_ lines: [String]) { historyLines = lines }

    func notify(title: String, text: String, expireMs: Int) {}
    func commandLine(_ text: String) { if !hidesInput { commandLineRequest = text } }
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
    func keyBindings(_ bindings: [KeyBinding]) { keyBindings = Set(bindings) }
    func map(_ frame: MapFrame?) {}
    func appMap(_ frame: MapFrame?) {}
    func mapDownload(_ download: MapDownload) {}
    func mapFile(_ file: MapFile) {}
    func sounds(_ sounds: Sounds) { self.sounds = sounds }
    func packagesChanged() {}
    func packageInstalled(_ path: String, result: PackageInstallResult, error: String) {}
    func errorConsoleEntry(_ entry: ErrorConsoleEntry) {}
    func errorConsoleCleared() {}
    func secureOffer(_ offered: Bool) { secureOffered = offered }

    func certificateRefused(_ certificate: RefusedCertificate?) {
        if certificate == nil { dismissedCertificate = nil }
        refusedCertificate = certificate == dismissedCertificate ? nil : certificate
    }
    func scriptsStopped(_ stopped: Bool) { scriptsStopped = stopped }
    func replayRecording(_ recording: Bool, file: String) {
        self.recording = recording
        savedReplay = file
    }
    func replay(_ replay: Replay) { self.replay = replay }
}
