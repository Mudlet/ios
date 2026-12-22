import Foundation

/// What the host asks of one profile's session, as native/api's IEngine (MudletEngine's MudletProfile);
/// IEngineControl has what is the whole engine's.
///
/// Where the C++ returns a QString that is empty once done, or a std::variant with a QString for why not, this throws
/// that QString as an EngineRefusal. An out parameter of the C++ is the return value here.
@MainActor
public protocol IEngine: AnyObject {
    /// tls: whether to encrypt the game connection; nil, as the engine would choose
    func connectTo(host: String, port: Int, tls: Bool?)
    func send(_ line: String)
    /// What the player typed while the game hides input: never echoed, logged or kept in the history
    func sendHidden(_ line: String)
    func dismissHidden()
    /// The input line completed, as Tab completes its last word or, fromHistory, from the history; empty for none
    func complete(_ text: String, fromHistory: Bool) -> String
    /// The input line's history, newest first
    func history() -> [String]
    func disconnectFromGame()
    /// Whether it reached the profile's engine, which runs it once the profile has started
    @discardableResult func runLua(_ code: String) -> Bool
    /// The UI's console in characters, which a game that asks is told (NAWS)
    func setScreenSize(columns: Int, rows: Int)
    /// The link with that id, as runs name it, of the console window (a mini console, user window or MXP frame), or of
    /// the main console where window is empty or "main"
    func link(window: String, id: Int) throws(EngineRefusal) -> ConsoleLink
    /// Follows it as a tap does, or picks item from its menu; else why nothing ran, as "disabled"
    func followLink(window: String, id: Int, item: Int?) throws(EngineRefusal)
    /// The main window's size in pixels, kept for the next profile too
    func setMainWindowSize(width: Int, height: Int) throws(EngineRefusal)
    /// What the main window is drawn on, kept for the next profile too
    func setMainWindowDevice(_ device: MainWindowDevice) throws(EngineRefusal)
    /// Up to count rows of a console from row first, which counts back from the end below 0; none for a name that is
    /// not a console's, or with no profile open
    func windowText(_ window: String, first: Int, count: Int) -> WindowText?
    /// Where the UI put a user window, in the main window's pixels, docked or floating
    func placeUserWindow(_ name: String, geometry: Rect, floating: Bool) throws(EngineRefusal)
    /// The dock's close button: hides the user window
    func closeUserWindow(_ name: String) throws(EngineRefusal)
    /// Enter on a window's command line holding text
    func sendWindowCommandLine(_ name: String, text: String) throws(EngineRefusal)
    /// What the player has typed in a text box so far, the whole of its text; returns what the box then holds, as
    /// Mudlet keeps it
    func setTextBoxText(_ name: String, text: String) throws(EngineRefusal) -> String
    /// The player's tap on a tab of an MXP frame's tab header, which brings that page, the MXP frame name, forward
    func selectFrameTab(_ name: String) throws(EngineRefusal)
    /// The player's tap on a link in a label's text, href as the label's text holds it, followed as Mudlet's GUI
    /// follows a click on it
    func followLabelLink(_ label: String, href: String) throws(EngineRefusal)
    /// What the UI's pointer did on a window
    func pointer(window: String, event: PointerEvent) throws(EngineRefusal)
    /// The image file, or icon, at path as PNG, scaled to size unless it is empty, or that frame of an animated one.
    /// Size is at most PngImage.maxSide a side.
    func image(path: String, size: Size, frame: Int?) throws(EngineRefusal) -> PngImage
    /// A click on a button or menu entry of IFrontend.buttonBars, by its id
    func pressButton(_ id: Int) throws(EngineRefusal)
    /// A click on a command of IFrontend.commands, by its id
    func activateCommand(_ id: Int) throws(EngineRefusal)
    /// A key pressed on the UI's input line, key and modifiers as Qt's key event gives them, and text what it typed
    /// where the UI knows (THeadlessSession::pressKey())
    func pressKey(_ key: Int, modifiers: Int, text: String?) throws(EngineRefusal) -> KeyPressResult
    /// What the UI's pointer did on the map, at a point of the last IFrontend.map frame: a press, a double-click or a
    /// wheel turn; its buttons are not read
    func mapPointer(_ event: PointerEvent) throws(EngineRefusal)
    /// Viewing the map, or editing it
    func setMapViewOnly(_ viewOnly: Bool) throws(EngineRefusal)
    /// The mapper window's map drawn from now on at scale device pixels to each of the window's, so that it is as sharp
    /// as the UI shows it, though never more than PngImage.maxSide a side; 1 again when the UI goes. Scale is from 1 to
    /// EngineLimits.maxMapScale. Density is the device pixels to each of the units the UI lays its own map out in, from
    /// 1 to EngineLimits.maxAppMapScale: a scale above it lays the map out in those units, so its rooms are drawn as on
    /// that map; one at or above scale lays it out in the window's pixels.
    func setMapScale(_ scale: Double, density: Double) throws(EngineRefusal)
    /// The app's own map, apart from the mapper window, drawn for IFrontend.appMap at size, in the map's pixels, with
    /// scale device pixels to each, from now on and for the next profile too; an empty size stops it. Scale is from 1
    /// to EngineLimits.maxAppMapScale.
    func setAppMapSize(_ size: Size, scale: Double) throws(EngineRefusal)
    /// What mapPointer does, at a point of the last IFrontend.appMap frame, in the map's pixels
    func appMapPointer(_ event: PointerEvent) throws(EngineRefusal)
    /// The rooms whose name holds text, ignoring case, and the room whose id it is
    func findRooms(_ text: String) throws(EngineRefusal) -> RoomList
    /// That map centred on the room until the player moves: the app's selecting it, the mapper's leaving its
    /// selection, as the desktop's map search does
    func showRoom(_ map: MapTarget, room: Int) throws(EngineRefusal)
    /// A drag and a pinch on that map: what its last frame drew moved by pan, in the frame's pixels, then zoomed by
    /// zoom (above 0, 2 showing the rooms twice as large) about the point about of it; the frames that draw it carry
    /// seq as MapViewInfo.moved. It stops following the player where it leaves the player off the middle.
    func moveMap(_ map: MapTarget, pan: Point, zoom: Double, about: Point, seq: Int64) throws(EngineRefusal)
    /// That map centred on the player's room, following the player again
    func followPlayer(_ map: MapTarget) throws(EngineRefusal)
    /// That map showing another level of the area it drew, or another area, until the player moves
    func showMapLevel(_ map: MapTarget, level: Int) throws(EngineRefusal)
    func showMapArea(_ map: MapTarget, area: Int) throws(EngineRefusal)
    /// A room of the map: its area, place, exits and steps from the player
    func roomInfo(_ room: Int) throws(EngineRefusal) -> RoomDetails
    /// The player walked to that room, as a double-click on it does
    func walkToRoom(_ room: Int) throws(EngineRefusal)
    /// The map's areas that have rooms, by name
    func mapAreas() throws(EngineRefusal) -> [MapAreaInfo]
    /// Edits of the map, as the desktop mapper's editing makes them: each that gives a room gives the one to show after
    /// it, the room edited or the one made
    func editRoom(_ room: Int, edit: RoomEdit) throws(EngineRefusal) -> RoomDetails
    /// One of the room's twelve exits led to the room to, or removed for 0, and with bothWays the exit back too
    func setRoomExit(_ room: Int, direction: String, to: Int, bothWays: Bool) throws(EngineRefusal) -> RoomDetails
    func lockRoomExit(_ room: Int, direction: String, locked: Bool) throws(EngineRefusal) -> RoomDetails
    /// A new room one place from that room that way, with exits both ways
    func addRoom(beside: Int, direction: String) throws(EngineRefusal) -> RoomDetails
    func deleteRoom(_ room: Int) throws(EngineRefusal)
    /// The player placed in that room, as a script's centerview() does
    func setPlayerRoom(_ room: Int) throws(EngineRefusal)
    func renameArea(_ area: Int, name: String) throws(EngineRefusal)
    /// The environments a room can be given, by number
    func mapEnvs() throws(EngineRefusal) -> [MapEnvInfo]
    /// Downloads the map the game offered and loads it in place of the profile's, as IFrontend.mapDownload follows
    func downloadMap() throws(EngineRefusal)
    /// Aborts that download, as the Abort of Mudlet's progress dialog does, while it still can be
    func cancelMapDownload() throws(EngineRefusal)
    /// Answers IFrontend.secureOffer as the GUI's Yes and No do: yes stores the secure port with TLS on and connects
    /// there; no connects again where it was and stops the profile asking. When it is refused as the profile is busy,
    /// the offer stands and IFrontend.secureOffer(true) comes again once no profile loads
    func answerSecureOffer(_ accept: Bool) throws(EngineRefusal)
    /// The GUI's emergency stop: true turns off the profile's triggers, aliases, timers and key bindings and keeps
    /// events from its scripts, false turns on again what it turned off, as IFrontend.scriptsStopped follows
    func setScriptsStopped(_ stopped: Bool) throws(EngineRefusal)
    /// The main console's timestamp button: whether each line's time shows beside it, saved for the profile's next
    /// load, as status timeStamps follows
    func setTimeStamps(_ shown: Bool) throws(EngineRefusal)
    /// The main console's replay recording button: true records what the game sends into a new file in the profile's
    /// log folder, false stops and saves it, as IFrontend.replayRecording follows
    func setReplayRecording(_ record: Bool) throws(EngineRefusal)
    /// The GUI's replay button and toolbar: plays the replay file at that whole path in the profile, holds the replay
    /// or lets it go on, ends it, and doubles or halves its speed within 1 and 1024 times, as IFrontend.replay follows
    func playReplay(_ path: String) throws(EngineRefusal)
    func setReplayPaused(_ paused: Bool) throws(EngineRefusal)
    func stopReplay() throws(EngineRefusal)
    func changeReplaySpeed(faster: Bool) throws(EngineRefusal)
    /// Files and text dropped on the main console at that point in the main window's pixels, as desktop's TConsole
    /// takes a drop: sysDropEvent for each file that exists, sysDropUrlEvent for text that is a URL
    func dropOnMainConsole(paths: [String], text: String, x: Int, y: Int) throws(EngineRefusal)

    /// Loads the map file at that whole path in place of the profile's map, or saves the map to it, as the Mapper tab
    /// of Mudlet's preferences does. It waits for nothing, as a large map takes seconds: IFrontend.mapFile says how it
    /// goes and how it ended, then answered is called, with why it did not begin or nil. The engine does nothing else
    /// until then, so any call that waits for it holds the main thread as long. Throws where there is no engine to ask,
    /// and never calls answered then.
    func loadMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal)
    func saveMapFile(_ path: String, answered: @escaping @MainActor (EngineRefusal?) -> Void) throws(EngineRefusal)
    /// Stops the map file loading or saving at its next step, where IFrontend.mapFile says it can be
    func cancelMapFile()
    /// Whether the engine has no map file, of any profile: while it has one, any call but cancelMapFile holds the main
    /// thread until it is done
    var isFree: Bool { get }
    /// Runs call now, or once the engine is free: what waits then runs in the order it was asked, the last alone of
    /// those of one key. For what the app asks by itself, as a frame comes or a window changes size; the player's own
    /// asks need it not, as the app takes none meanwhile.
    func whenFree(_ key: String, _ call: @escaping @MainActor () -> Void)
    /// Empties the profile's map as the Mapper tab's "Delete map" does, keeping the map files saved before
    func deleteMap() throws(EngineRefusal)
    func proxy() throws(EngineRefusal) -> Proxy
    /// Kept with the profile and used from its next connection
    func setProxy(_ proxy: Proxy) throws(EngineRefusal)
    /// The profile's settings named in keys, by the keys Lua's getConfig() takes, each a bool, a double or a string; a
    /// key the engine does not know is left out
    func settings(_ keys: [String]) throws(EngineRefusal) -> [String: Variant]
    /// Changes them as Lua's setConfig() does; returns each key it did not take, with why
    func setSettings(_ values: [String: Variant]) throws(EngineRefusal) -> [String: String]
    /// Depth first, each folder before what is in it, in the editor's order
    func scriptItems(_ kind: ScriptItemKind) throws(EngineRefusal) -> [ScriptItemInfo]
    /// All of an item's fields, by the names editScriptItem takes
    func scriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal) -> [String: Variant]
    /// The new item's id: in the folder parent, or at the top level for 0, at position among the items shown there
    func addScriptItem(_ kind: ScriptItemKind, parent: Int, position: Int, folder: Bool, name: String) throws(EngineRefusal) -> Int
    /// Sets the fields given, keeps the rest, and saves the item as the editor's save does; a compile error is no
    /// refusal, as scriptItem then gives it
    func editScriptItem(_ kind: ScriptItemKind, item: Int, fields: [String: Variant]) throws(EngineRefusal)
    func enableScriptItem(_ kind: ScriptItemKind, item: Int, enabled: Bool) throws(EngineRefusal)
    func moveScriptItem(_ kind: ScriptItemKind, item: Int, parent: Int, position: Int) throws(EngineRefusal)
    func deleteScriptItem(_ kind: ScriptItemKind, item: Int) throws(EngineRefusal)
    /// Where text is in the items scriptItems gives, as the desktop editor's search finds it, at most limit places
    func searchScriptItems(_ text: String, caseSensitive: Bool, wholeWord: Bool, limit: Int) throws(EngineRefusal) -> ScriptSearch
    /// The members of the table path names, or the globals for an empty path, in the Variables view's order, the
    /// hidden ones only when showHidden
    func variables(_ path: [VariableKey], showHidden: Bool) throws(EngineRefusal) -> Variables
    /// The profile's packages in the order they were installed, as the desktop's Package Manager lists them
    func packages() throws(EngineRefusal) -> [PackageInfo]
    /// Installs the package file at path as the Package Manager's install from a file does, sysInstall included;
    /// IFrontend.packageInstalled answers unless it is refused here
    func installPackage(_ path: String) throws(EngineRefusal)
    /// Removes it as the Package Manager's Remove does, sysUninstall included
    func uninstallPackage(_ name: String) throws(EngineRefusal)
    /// Nothing for code that compiles. The code is not run, and no profile need be open
    func checkLua(_ code: String) -> LuaProblem?
    /// The error console's entries since the profile loaded or the console was last cleared, oldest first, within
    /// EngineLimits' maxErrorConsole limits
    func errorConsole() -> [ErrorConsoleEntry]
    func clearErrorConsole()
}

extension IEngine {
    /// Returns once the engine is free, which it then is until the caller next waits: for what is asked a while after
    /// the player did, as a search once typing pauses or a drop once its files are read
    public func untilFree() async {
        while !isFree {
            await withCheckedContinuation { freed in
                whenFree("until \(UUID().uuidString)") { freed.resume() }
            }
        }
    }
}
