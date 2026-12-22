import Foundation

/// What the host asks of the whole engine, apart from any one profile, as native/api's IEngineControl: its profiles,
/// and the app's state. A profile it starts is told to IEngineHost, with the IEngine that runs it.
@MainActor
public protocol IEngineControl: AnyObject {
    /// The app in front (active) or not, and its window minimized or sent to the background; leaving the front saves,
    /// answered as one `save()` is
    func setAppState(active: Bool, minimized: Bool)
    /// Writes every open profile now, as the system may stop the engine without warning. While the engine runs, each
    /// call is answered by one `IEngineHost.engineStatus` `save`, in the order called:
    /// - `saved` once the profiles are written: at once when no profile runs, loads or closes, unless a close since the
    ///   last answer did not save; after a load ends; or once the closing ones, which save themselves, have closed
    /// - `not saved: ` and why, the profiles still running being written all the same; the reasons, joined by `; `:
    ///   - a close that did not write its profile, since the last answer or while the save waited or ran
    ///   - a profile a script opened with `loadProfile()` that closed unsaved since the last answer
    ///   - the save's own error, or why it ended unanswered
    /// - `not saved: closing`, as the engine stops, for one still waiting, followed by the closes that did not write
    ///   their profile, each after `; `
    ///
    /// One called while a save runs is answered after it, by the save that follows it, which keeps what changed since
    /// the running one began. A load that never ends, or a profile stuck stopping, leaves the saves waiting for it
    /// unanswered. A profile whose close failed can be named twice in one answer, for its close and in the save's own
    /// error. A close that failed while another profile loaded can be named again by a later answer, a profile's own
    /// close then as a script's, as the loading profile's session lists it too. The host must not call `save()` from
    /// within `engineStatus`, where the answers would come out of order; the Swift host, which hops to the main actor
    /// first, never does.
    func save()

    /// The last opened or created first
    func profiles() -> [Profile]
    /// Creates a profile, or updates the one with that name, ignoring case
    func saveProfile(_ profile: Profile) throws(EngineRefusal)
    /// With onlyUnused, a profile that holds more than its connection details is left as it is, and that is no refusal
    func deleteProfile(_ name: String, onlyUnused: Bool) throws(EngineRefusal)
    /// Starts that profile. With alongside, beside those open, leaving it as it is if already open; without, first
    /// closing and saving the others. The passwords are for this run only.
    func openProfile(_ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool) throws(EngineRefusal)
    /// As openProfile, without waiting for the engine's load of the profile, which runs in the open: a first load
    /// installs Mudlet's default packages, seconds on a fast device. `answered` is given the engine's refusal, or nil,
    /// once the open is over, after the open's `IEngineHost.profileOpened`. Throws only a refusal known at once; the
    /// engine's come to `answered`, as does the one for an engine stopped before it answered.
    func openProfile(
        _ name: String, passwords: ProfilePasswords, connect: Bool, alongside: Bool,
        answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal)
    /// Saves and closes that open profile
    func closeProfile(_ name: String) throws(EngineRefusal)
    /// What takes a profile's requests while no profile is open: a connect or Lua there may open one
    func defaultSession() -> (any IEngine)?
    /// Whether a restore is yet to reopen a profile the engine before this one had open
    func restorePending() -> Bool
    /// The open profile the player now looks at, as a desktop tab brought forward
    func setFront(_ name: String)
    /// Runs call now, or once the engine has no map file, as IEngine.whenFree does, for what is asked of no one profile
    func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void)
    /// The UI's console in characters, Mudlet's main window in pixels and what it is drawn on, as each profile opened
    /// later starts with them until it is given its own: kept, not given to the profiles open now
    func setStartScreenSize(columns: Int, rows: Int)
    func setStartMainWindowSize(width: Int, height: Int)
    func setStartMainWindowDevice(_ device: MainWindowDevice)
    /// The player's answer to IEngineHost.filePick id: the path of the file chosen, copied where the request said, or
    /// empty for a cancel or a failure, which the script's invokeFileDialog() returns. An id no longer waiting, as one
    /// a newer pick replaced or one asked before the engine stopped, is ignored. Call it from the picker's own
    /// callback, not through the main queue or a main-actor Task: a pick asked during a call into the engine holds
    /// that call until answered, and a call made from a block of the main queue lets no other block of it run.
    func answerFilePick(id: Int64, path: String)
}

/// What an engine tells the host of its profiles as they open and close, and of itself, as native/api's IEngineHost
@MainActor
public protocol IEngineHost: AnyObject {
    /// A profile began to open, run by session; what it shows goes to the frontend returned, until profileClosed.
    /// passwordGiven: it was opened with a password for this run
    func profileOpened(_ name: String, session: any IEngine, state: ProfileState, passwordGiven: Bool) -> any IFrontend
    func profileState(_ name: String, state: ProfileState)
    /// The open profile was given a password for this run, or the one it had was withdrawn
    func profilePasswordGiven(_ name: String, given: Bool)
    func profileClosed(_ name: String)
    /// What the engine lists of a profile changed other than by a saveProfile, as when the player took the game's
    /// secure port
    func profilesChanged()
    /// A status of the whole engine, as its heartbeat or font, apart from any profile; `save` answers one
    /// `IEngineControl.save()`, each in turn
    func engineStatus(_ key: String, value: String)
    /// Where what an engine shows with no profile open goes
    func controlFrontend() -> any IFrontend
    /// The device's clipboard, as a script's getClipboardText() reads it, during the script's call, and
    /// setClipboardText() writes it
    func clipboardText() -> String
    func setClipboardText(_ text: String)
    /// A script's invokeFileDialog() waits for the player to choose a file, or a folder, titled title, which the app
    /// copies into location; IEngineControl.answerFilePick(id:path:) answers it, as late as the player takes, while the
    /// engine runs the game on. A newer request replaces this one, whose script gets an empty path, and
    /// filePickEnded(id:) says so. Stopping the engine ends every pick too, and the host is told nothing of it: no
    /// filePickEnded(id:), nor anything else, reaches the host after stop(), though the bridge's own sink is told
    /// (MudletBridge.h, stop()); a pick asked once the stop has begun returns "" to its script without reaching the
    /// host. The app takes down any picker itself as it stops the engine. It may come during a call of the app's into
    /// the engine, which waits for the answer: see answerFilePick(id:path:) for where to answer from.
    func filePick(id: Int64, folder: Bool, title: String, location: String)
    /// The file pick id waits no longer, unanswered, as a newer one replaced it: a picker shown for it goes, as its
    /// answer would be ignored. Not told of one answered with answerFilePick(id:path:).
    func filePickEnded(id: Int64)
    /// A script's openUrl() or openWebPage() for a valid URL: whether the app opened it, during the script's call
    func openWebPage(_ url: URL) -> Bool
    /// A script's ttsSpeak() or queued line, during the script's call: true when the app's screen reader took it,
    /// false for the engine's text to speech to say it
    func speakForScripts(_ text: String) -> Bool
}
