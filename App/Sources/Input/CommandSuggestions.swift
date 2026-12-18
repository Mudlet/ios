import Foundation
import MudletSuggest
import Observation
import os

/// Each profile's command suggestions and pinned commands for the app's life: one `SuggestionSession` and one
/// `PinnedCommands` per profile, loaded the first time the game screen shows that profile, and kept in Application
/// Support as `suggest/<profile>.txt` and `suggest/<profile>.pins`.
@MainActor
enum CommandSuggestions {
    private nonisolated static let log = Logger(subsystem: "org.mudlet.mudlet", category: "MudletSuggest")
    // Its one queue runs every suggestion's work, loading and saving included, off the main thread
    private static let worker = QueueWorker(label: "org.mudlet.suggestions")
    private static let registry = SuggesterRegistry()
    private static var sessions: [String: SuggestionSession] = [:]
    private static var pins: [String: PinnedCommands] = [:]
    private static var states: [String: SuggestionState] = [:]

    /// Where the profiles' suggestions and pinned commands are saved
    nonisolated static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "suggest", directoryHint: .isDirectory)
    }

    /// The state the game screen shows for `profile`, loaded the first time it is asked for
    static func state(for profile: String) -> SuggestionState {
        if let state = states[profile] { return state }
        let session = SuggestionSession(
            suggester: registry.forProfile(profile), store: SuggestFile.forProfile(folder, profile), worker: worker,
            log: report)
        let pinned = PinnedCommands(store: SuggestFile.pinsForProfile(folder, profile), worker: worker, log: report)
        let state = SuggestionState(session: session, pins: pinned)
        sessions[profile] = session
        pins[profile] = pinned
        states[profile] = state
        session.open()
        pinned.open()
        return state
    }

    /// Deletes a deleted profile's suggestions and pinned commands, and drops them from memory
    static func forget(_ profile: String) {
        registry.remove(profile)
        sessions.removeValue(forKey: profile)?.discard()
        pins.removeValue(forKey: profile)
        states.removeValue(forKey: profile)?.detach()
        let folder = folder
        // After the discard on the one worker queue, and after any pin asked for before: neither writes again
        _ = worker.schedule(0) {
            let left = [SuggestFile.forProfile(folder, profile), SuggestFile.pinsForProfile(folder, profile)].count {
                !$0.delete()
            }
            if left > 0 { log.error("a deleted profile's suggestion files were not deleted: \(left)") }
        }
    }

    /// Saves what each profile learned since its last save, as the app leaves the front and may be ended
    static func saveAll() {
        for session in sessions.values { session.save() }
    }

    // Never a command or a line: the session gives none
    private nonisolated static func report(_ message: String, _ error: (any Error)?) {
        log.warning(
            "\(message, privacy: .public) \(error.map { String(describing: type(of: $0)) } ?? "", privacy: .public)")
    }
}

/// The input line's suggestions and pinned commands for one profile, for the game screen: what was last answered, the
/// pins, and what to tell them.
@MainActor @Observable
final class SuggestionState {
    /// The suggestions for the input line as it was a moment ago; it shows their ghost only if it still is so
    private(set) var answer: SuggestionSession.Answer?
    /// The answer to the latest search, or nil before the first
    private(set) var searchAnswer: SuggestionSession.SearchAnswer?
    /// The pinned commands, in the order they were pinned: empty until the profile's file has loaded
    private(set) var pinned: [String] = []

    @ObservationIgnored private let session: SuggestionSession
    @ObservationIgnored private let pins: PinnedCommands
    // While the game hides input nothing is pinned, though nothing offers a pin then either
    @ObservationIgnored private var hidden = false

    init(session: SuggestionSession, pins: PinnedCommands) {
        self.session = session
        self.pins = pins
        // The listeners are called on the worker's queue, in order, which the main queue keeps and a Task would not
        session.listener = { [weak self] answer in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.answer = answer } }
        }
        session.searchListener = { [weak self] answer in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.searchAnswer = answer } }
        }
        pins.listener = { [weak self] pinned in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.pinned = pinned } }
        }
    }

    fileprivate func detach() {
        session.listener = nil
        session.searchListener = nil
        pins.listener = nil
    }

    /// The ghost to show after the cursor while the line is still `input` with the cursor at `cursor`
    func ghost(input: String, cursor: Int) -> String? {
        guard !hidden, let answer, answer.input == input, answer.cursor == cursor else { return nil }
        return answer.suggestions.ghost
    }

    func inputChanged(_ text: String, cursor: Int) { session.inputChanged(text, cursor: cursor) }

    func hiddenChanged(_ hidden: Bool) {
        self.hidden = hidden
        session.hiddenChanged(hidden)
    }

    func search(_ query: String) { session.search(query) }
    func forget(_ command: String) { session.forget(command) }

    /// How many commands can be pinned
    var maxPins: Int { pins.max }
    /// Whether one more command can be pinned
    var canPin: Bool { pinned.count < maxPins }

    func pin(_ command: String) {
        if !hidden { pins.pin(command) }
    }

    func unpin(_ command: String) { pins.unpin(command) }
    func sent(_ command: String) { session.sent(command) }
    func sentHidden() { session.sentHidden() }
    func linesShown(_ lines: [String]) { session.linesShown(lines) }
    func save() { session.save() }
}
