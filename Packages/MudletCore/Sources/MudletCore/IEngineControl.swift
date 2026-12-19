import Foundation

/// What the host asks of the whole engine, apart from any one profile, as native/api's IEngineControl: its profiles,
/// and the app's state. A profile it starts is told to IEngineHost, with the IEngine that runs it.
@MainActor
public protocol IEngineControl: AnyObject {
    /// The app in front (active) or not, and its window minimized or sent to the background; leaving the front saves,
    /// answered as one `save()` is
    func setAppState(active: Bool, minimized: Bool)
    /// Writes every open profile now, as the system may stop the engine without warning. While the engine runs, each
    /// call is answered by one `IEngineHost.engineStatus` `save`, in the order called: `saved` (at once when no profile
    /// is loaded, or once the closing ones, which save themselves, have closed), `not saved: ` and why, or
    /// `not saved: closing` while the engine stops. One called while a save runs is answered after it, by the save that
    /// follows it, which keeps what changed since the running one began.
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
    /// Saves and closes that open profile
    func closeProfile(_ name: String) throws(EngineRefusal)
    /// What takes a profile's requests while no profile is open: a connect or Lua there may open one
    func defaultSession() -> (any IEngine)?
    /// Whether a restore is yet to reopen a profile the engine before this one had open
    func restorePending() -> Bool
    /// The open profile the player now looks at, as a desktop tab brought forward
    func setFront(_ name: String)
    /// The UI's console in characters, Mudlet's main window in pixels and what it is drawn on, as each profile opened
    /// later starts with them until it is given its own: kept, not given to the profiles open now
    func setStartScreenSize(columns: Int, rows: Int)
    func setStartMainWindowSize(width: Int, height: Int)
    func setStartMainWindowDevice(_ device: MainWindowDevice)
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
    /// A script's invokeFileDialog(): the path of the file the player chose, copied into location, or empty for a
    /// cancel. Returns only once the player has answered, running the event loop meanwhile.
    func pickFile(folder: Bool, title: String, location: String) -> String
    /// A script's openUrl() or openWebPage() for a valid URL: whether the app opened it, during the script's call
    func openWebPage(_ url: URL) -> Bool
    /// A script's ttsSpeak() or queued line, during the script's call: true when the app's screen reader took it,
    /// false for the engine's text to speech to say it
    func speakForScripts(_ text: String) -> Bool
}
