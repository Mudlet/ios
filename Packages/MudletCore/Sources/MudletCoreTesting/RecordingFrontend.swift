import Foundation
import MudletCore

/// One call an engine made on an IFrontend
public enum FrontendEvent: Sendable, Hashable {
    case line(text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64)
    case lineUpdated(lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool)
    case tail(text: String, runs: [ColorRun], isPrompt: Bool, time: Int64)
    case cleared
    case notify(title: String, text: String, expireMs: Int)
    case status(key: String, value: String)
    case hiddenInput(Bool)
    case history([String])
    case commandLine(String)
    case announce(text: String, assertive: Bool)
    case linksChanged([Int])
    case attention(Int)
    case moveTypedLine
    case windows([ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo])
    case windowText(window: String, text: WindowText)
    case mainArea(MainArea)
    case windowCommandLine(name: String, text: String)
    case buttonBars([ButtonBar])
    case commands([AddonCommandInfo])
    case keyBindings([KeyBinding])
    case map(MapFrame?)
    case appMap(MapFrame?)
    case mapDownload(MapDownload)
    case mapFile(MapFile)
    case sounds(Sounds)
    case packagesChanged
    case packageInstalled(path: String, result: PackageInstallResult, error: String)
    case errorConsoleEntry(ErrorConsoleEntry)
    case errorConsoleCleared
    case secureOffer(Bool)
    case certificateRefused(RefusedCertificate?)
    case scriptsStopped(Bool)
    case replayRecording(Bool, file: String)
    case replay(Replay)
}

/// An IFrontend that keeps every call, in order, for tests and previews to read back
@MainActor
public final class RecordingFrontend: IFrontend {
    public private(set) var events: [FrontendEvent] = []
    /// The last value of each status key, as the engine keeps them
    public private(set) var statuses: [String: String] = [:]

    /// Called once a line is kept, for a frontend that does something of its own at one
    public var onLine: () -> Void = {}

    public init() {}

    /// The main console's lines' text, in order, prompts included
    public var lineTexts: [String] {
        events.compactMap {
            if case let .line(text, _, _, _, _) = $0 { text } else { nil }
        }
    }

    public func removeAll() {
        events.removeAll()
    }

    public func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64) {
        events.append(.line(text: text, runs: runs, isPrompt: isPrompt, time: time, lineId: lineId))
        onLine()
    }

    public func lineUpdated(_ lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool) {
        events.append(.lineUpdated(lineId: lineId, text: text, runs: runs, isPrompt: isPrompt, deleted: deleted))
    }

    public func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64) {
        events.append(.tail(text: text, runs: runs, isPrompt: isPrompt, time: time))
    }

    public func cleared() { events.append(.cleared) }

    public func notify(title: String, text: String, expireMs: Int) {
        events.append(.notify(title: title, text: text, expireMs: expireMs))
    }

    public func status(_ key: String, value: String) {
        statuses[key] = value
        events.append(.status(key: key, value: value))
    }

    public func hiddenInput(_ wanted: Bool) { events.append(.hiddenInput(wanted)) }
    public func history(_ lines: [String]) { events.append(.history(lines)) }
    public func commandLine(_ text: String) { events.append(.commandLine(text)) }
    public func announce(_ text: String, assertive: Bool) { events.append(.announce(text: text, assertive: assertive)) }
    public func linksChanged(_ ids: [Int]) { events.append(.linksChanged(ids)) }
    public func attention(_ ms: Int) { events.append(.attention(ms)) }
    public func moveTypedLine() { events.append(.moveTypedLine) }

    public func windows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) {
        events.append(.windows(windows, labels: labels, textBoxes: textBoxes))
    }

    public func windowText(_ window: String, text: WindowText) { events.append(.windowText(window: window, text: text)) }
    public func mainArea(_ area: MainArea) { events.append(.mainArea(area)) }
    public func windowCommandLine(_ name: String, text: String) { events.append(.windowCommandLine(name: name, text: text)) }
    public func buttonBars(_ bars: [ButtonBar]) { events.append(.buttonBars(bars)) }
    public func commands(_ commands: [AddonCommandInfo]) { events.append(.commands(commands)) }
    public func keyBindings(_ bindings: [KeyBinding]) { events.append(.keyBindings(bindings)) }
    public func map(_ frame: MapFrame?) { events.append(.map(frame)) }
    public func appMap(_ frame: MapFrame?) { events.append(.appMap(frame)) }
    public func mapDownload(_ download: MapDownload) { events.append(.mapDownload(download)) }
    public func mapFile(_ file: MapFile) { events.append(.mapFile(file)) }
    public func sounds(_ sounds: Sounds) { events.append(.sounds(sounds)) }
    public func packagesChanged() { events.append(.packagesChanged) }

    public func packageInstalled(_ path: String, result: PackageInstallResult, error: String) {
        events.append(.packageInstalled(path: path, result: result, error: error))
    }

    public func errorConsoleEntry(_ entry: ErrorConsoleEntry) { events.append(.errorConsoleEntry(entry)) }
    public func errorConsoleCleared() { events.append(.errorConsoleCleared) }
    public func secureOffer(_ offered: Bool) { events.append(.secureOffer(offered)) }
    public func certificateRefused(_ certificate: RefusedCertificate?) { events.append(.certificateRefused(certificate)) }
    public func scriptsStopped(_ stopped: Bool) { events.append(.scriptsStopped(stopped)) }
    public func replayRecording(_ recording: Bool, file: String) { events.append(.replayRecording(recording, file: file)) }
    public func replay(_ replay: Replay) { events.append(.replay(replay)) }
}

/// An IEngineHost that gives each profile a RecordingFrontend and keeps what it was told
@MainActor
public final class RecordingEngineHost: IEngineHost {
    public enum Event: Sendable, Hashable {
        case opened(String, state: ProfileState, passwordGiven: Bool)
        case state(String, ProfileState)
        case passwordGiven(String, Bool)
        case closed(String)
        case profilesChanged
        case engineStatus(key: String, value: String)
        case filePick(id: Int64, folder: Bool, title: String, location: String)
        case filePickEnded(id: Int64)
    }

    public private(set) var events: [Event] = []
    /// Each open profile's frontend and session, by name
    public private(set) var frontends: [String: RecordingFrontend] = [:]
    public private(set) var sessions: [String: any IEngine] = [:]
    public let control = RecordingFrontend()
    public var clipboard = ""
    /// The URLs and speech scripts asked for
    public private(set) var openedPages: [URL] = []
    public private(set) var spoken: [String] = []

    public init() {}

    public func profileOpened(_ name: String, session: any IEngine, state: ProfileState, passwordGiven: Bool) -> any IFrontend {
        events.append(.opened(name, state: state, passwordGiven: passwordGiven))
        let frontend = RecordingFrontend()
        frontends[name] = frontend
        sessions[name] = session
        return frontend
    }

    public func profileState(_ name: String, state: ProfileState) { events.append(.state(name, state)) }
    public func profilePasswordGiven(_ name: String, given: Bool) { events.append(.passwordGiven(name, given)) }

    public func profileClosed(_ name: String) {
        events.append(.closed(name))
        frontends[name] = nil
        sessions[name] = nil
    }

    public func profilesChanged() { events.append(.profilesChanged) }
    public func engineStatus(_ key: String, value: String) { events.append(.engineStatus(key: key, value: value)) }
    public func controlFrontend() -> any IFrontend { control }
    public func clipboardText() -> String { clipboard }
    public func setClipboardText(_ text: String) { clipboard = text }

    public func filePick(id: Int64, folder: Bool, title: String, location: String) {
        events.append(.filePick(id: id, folder: folder, title: title, location: location))
    }

    public func filePickEnded(id: Int64) {
        events.append(.filePickEnded(id: id))
    }

    public func openWebPage(_ url: URL) -> Bool {
        openedPages.append(url)
        return true
    }

    public func speakForScripts(_ text: String) -> Bool {
        spoken.append(text)
        return true
    }
}
