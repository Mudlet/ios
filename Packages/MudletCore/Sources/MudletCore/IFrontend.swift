/// Everything the engine tells its host about one profile, as native/api's IFrontend. The engine calls it on the main
/// actor, where Qt's event loop runs on iOS, and every argument is a plain value.
@MainActor
public protocol IFrontend: AnyObject {
    /// time: when the game's text arrived, or the profile wrote it, in milliseconds since the epoch, as the console's
    /// timestamps show it. lineId: what lineUpdated names the line by, 0 for a line it never does.
    func line(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64, lineId: Int64)
    /// A script changed or deleted a line already sent by line, named by its lineId
    func lineUpdated(_ lineId: Int64, text: String, runs: [ColorRun], isPrompt: Bool, deleted: Bool)
    /// The line still being written below the last one, shown until it is replaced; empty for none
    func tail(_ text: String, runs: [ColorRun], isPrompt: Bool, time: Int64)
    /// The console was emptied: every line sent before, and the tail, are gone
    func cleared()
    /// A script's showNotification(); expireMs: how long it shows, as the script asked, or 0 for none given
    func notify(title: String, text: String, expireMs: Int)
    /// A named value of the engine's state: Android's docs/protocol.md, "Status keys", lists them
    func status(_ key: String, value: String)
    /// The game hides what the player types, as for a password, or has stopped
    func hiddenInput(_ wanted: Bool)
    /// The input line's history, newest first, once a profile has loaded; IEngine.history() is read at other times
    func history(_ lines: [String])
    /// A script set the whole input line
    func commandLine(_ text: String)
    /// What a script asks screen readers to say; assertive interrupts what they are saying
    func announce(_ text: String, assertive: Bool)
    /// What IEngine.link gives for these links may have changed
    func linksChanged(_ ids: [Int])
    /// A script's alert() or the game's bell asks for the player's attention for that long, 0 until they come back
    func attention(_ ms: Int)
    /// What the player typed ahead of the game hiding input is to move from the input line into the masked one
    func moveTypedLine()
    /// Every window the profile's scripts made, parents first, and what each of its labels shows and text boxes hold:
    /// whole each time, empty with no profile open
    func windows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo])
    /// A console's last WindowText.recentRows rows, as they may have changed; IEngine.windowText is read at other times
    func windowText(_ window: String, text: WindowText)
    /// Sent when it changes
    func mainArea(_ area: MainArea)
    /// A script set a window's command line, or Mudlet emptied it after a command
    func windowCommandLine(_ name: String, text: String)
    /// The profile's button bars, in the order of its actions: whole each time, empty with no profile open
    func buttonBars(_ bars: [ButtonBar])
    /// The commands the profile's packages added, in the order they were added: whole each time, empty with no profile
    /// open
    func commands(_ commands: [AddonCommandInfo])
    /// The keys IEngine.pressKey gives a binding of the profile now, each once: whole each time, empty with no profile
    /// open
    func keyBindings(_ bindings: [KeyBinding])
    /// The map drawn again while the mapper window shows; none once it hides or goes, or the map could not be drawn
    func map(_ frame: MapFrame?)
    /// The app's own map (IEngine.setAppMapSize) drawn again, as it was asked for or as it changed; none while there is
    /// nothing to draw, as with no profile open or a map with no rooms, and once as an empty size stops it, with
    /// nothing more until a size is asked for again
    func appMap(_ frame: MapFrame?)
    /// The map the game offers and the download of it, on each change; as none offered once a profile closes
    func mapDownload(_ download: MapDownload)
    /// A map file being loaded or saved, from inside the call that does it
    func mapFile(_ file: MapFile)
    /// On each change; as none played and nothing muted once a profile closes
    func sounds(_ sounds: Sounds)
    /// A package was installed or removed, by the UI, a script or the profile's default packages
    func packagesChanged()
    /// The answer to IEngine.installPackage for the file at path: why, where it did not install cleanly
    func packageInstalled(_ path: String, result: PackageInstallResult, error: String)
    /// A new entry of the error console; IEngine.errorConsole() is read at other times
    func errorConsoleEntry(_ entry: ErrorConsoleEntry)
    /// IEngine.clearErrorConsole() emptied it
    func errorConsoleCleared()
    /// The game offers its secure port while the connection is not encrypted, for IEngine.answerSecureOffer; not
    /// offered once answered, once its connection ends and with no profile open; offered again after an answer refused
    /// as the profile was busy
    func secureOffer(_ offered: Bool)
    /// Why the last secure connection ended, when it was the game's certificate; none once the next connection is
    /// tried and with no profile open
    func certificateRefused(_ certificate: RefusedCertificate?)
    /// Whether the profile's scripts are stopped, by IEngine.setScriptsStopped, on each change, and false once it
    /// closes
    func scriptsStopped(_ stopped: Bool)
    /// Whether the profile records a replay, on each change, and the name of the file in its log folder of the last
    /// recording saved since it loaded, empty for none; false and empty once it closes
    func replayRecording(_ recording: Bool, file: String)
    /// A replay of the profile, whether the player or a script began it, as it starts, is held or let go, changes speed
    /// and ends; none playing once the profile closes
    func replay(_ replay: Replay)
}
