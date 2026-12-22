import Foundation
import Observation

/// The script windows' part of an open profile (Android's ScriptWindowsClient): the windows, button bars, commands
/// and key bindings the engine describes, for the game screen to draw, and what the player does with them. The app's
/// IFrontend passes on the calls about them; the engine answers each request at once, on the main thread.
@MainActor @Observable
public final class ScriptWindowsSession {
    private let engine: any IEngine
    private let preferences: PackageInterfacePreferences

    /// The windows as the engine last gave them
    public private(set) var state = ScriptWindows()
    /// Each console's rows as the engine last pushed them, by name
    public private(set) var texts: [String: WindowText] = [:]
    /// What scripts set the windows' command lines to, by name, until the screen shows it and calls commandLineShown
    public private(set) var commandLines: [String: String] = [:]
    /// The profile's button bars, its packages' commands and the keys its bindings take, each as last sent whole
    public private(set) var buttonBars: [ButtonBar] = []
    public private(set) var commands: [AddonCommandInfo] = []
    public private(set) var keyBindings: Set<KeyBinding> = []
    /// The packages whose interface the player shows though they do not declare that it fits a phone
    public private(set) var shownAnyway: Set<String>
    /// Whether Mudlet's main window, as the game screen last gave it, is not compact: there every package's interface
    /// is drawn, as on the desktop, whatever shownAnyway holds
    public private(set) var largeWindow = false
    /// A prompt: link in a label was followed: the input line is to take the focus and call inputFocusTaken
    public private(set) var focusInput = false

    private var sentSize: Size?
    private var sentDevice: MainWindowDevice?
    private var wantedSize: Size?
    private var wantedDevice: MainWindowDevice?
    private var sentPlacements: [String: Placement] = [:]
    // What the player has typed in each text box that the engine has not been sent
    private var typing: [String: String] = [:]
    // The text boxes the player is in, what each held from the engine as they entered it, and those the player has
    // typed in and whose typing the engine has taken since
    private var entered: Set<String> = []
    private var textAtEntry: [String: String] = [:]
    private var sentWhileIn: Set<String> = []
    private var typedWhileIn: Set<String> = []
    // A memo of the engine's answers, which a view's body reads: kept out of observation, so that filling it as a
    // label draws does not draw the label again
    @ObservationIgnored private var images: [ImageKey: PngImage] = [:]
    @ObservationIgnored private var imageOrder: [ImageKey] = []
    /// The text sizes the player pinched the consoles to, which a script's size gives way to
    public let zooms: ConsoleZooms
    /// Opens a web link of a label, which is the app's to follow, not the engine's
    public var openWeb: (URL) -> Void = { _ in }

    // The last change of the windows at which a copy of each label missed an image, and the change each last drew
    // at; and the last change at which each label was to draw again for one, decided at each change and not as a
    // label draws: one session draws a label in each of an iPad's windows, and each copy must be told the same. A
    // miss is kept though another copy finds the image, as the copy that missed it must still draw again; the
    // misses and retries of a label that leaves the windows are kept, as an iPad's window not drawn while it was
    // gone may still hold a copy drawn without it, so they are as many as the names of the labels that missed one.
    // Ignored, as is the count of changes, which a label reads as it draws: Observation would draw it again at each
    // change whatever its retry says
    @ObservationIgnored private var missedAt: [String: Int] = [:]
    @ObservationIgnored private var drawnAt: [String: Int] = [:]
    @ObservationIgnored private var retriedAt: [String: Int] = [:]
    @ObservationIgnored private var windowsChanges = 0
    /// How often the engine was free again after an image or a link was asked for while it had a map file: for a task
    /// that asks to run again
    public private(set) var timesFreed = 0

    /// Asked as the label draws: the last change of the windows after a copy of the label missed an image as it drew,
    /// which differs from what a copy drawn before it was given, so that the label, drawn from its own
    /// info alone, draws again and asks for it once more, as a QLabel asks for a missing image each time it paints;
    /// nil if it never missed one. The same for every copy of the label until such a change; it notes the change the
    /// label drew at, so that one that no longer asks for an image it missed is not drawn again for it
    public func retryImages(for label: String) -> Int? {
        drawnAt[label] = windowsChanges
        return retriedAt[label]
    }

    /// The most images kept, the oldest let go first; one let go is asked for again when a label shows it
    public static let maxImages = 64

    public init(
        engine: any IEngine, profile: String, preferences: PackageInterfacePreferences = .init(),
        zoomStore: any ConsoleZoomStore = UserDefaults.standard
    ) {
        self.engine = engine
        self.preferences = preferences
        zooms = ConsoleZooms(profile: profile, store: zoomStore) { code in
            guard !engine.isFree else { return engine.runLua(code) }
            engine.whenFree(code) { engine.runLua(code) }
            return true
        }
        shownAnyway = preferences.shownAnyway(profile: profile)
        self.profile = profile
    }

    private let profile: String

    /// What of state the game screen draws: less the windows and borders of packages made for larger screens that
    /// shownAnyway does not name, unless the window is large, and the starter UI's once such a package is drawn
    public var drawn: ScriptWindows { state.drawn(shownAnyway: shownAnyway, largeWindow: largeWindow) }

    /// Whether the package manager offers the switch that shows a package's interface anyway
    public func offersShowAnyway(_ package: PackageInfo) -> Bool {
        state.offersShowAnyway(package, shownAnyway: shownAnyway)
    }

    // MARK: What IFrontend passes on

    public func windows(_ windows: [ScriptWindowInfo], labels: [LabelInfo], textBoxes: [TextBoxInfo]) {
        let before = state.textBoxes
        state.windowsChanged(windows, labels: labels, textBoxes: textBoxes)
        windowsChanges &+= 1
        let names = Set(windows.map(\.name))
        drawnAt = drawnAt.filter { names.contains($0.key) }
        // A label not drawn since a copy missed one is still to ask: the windows can change more than once before
        // SwiftUI draws it again
        for (name, missed) in missedAt where names.contains(name) && missed >= drawnAt[name, default: -1] {
            retriedAt[name] = windowsChanges
        }
        // A label hidden or gone under the mouse is left, as the desktop leaves it, a button held on it or not; the view
        // that would say so, or that the button lifted, is gone
        if let hovered, !windows.contains(where: { $0.kind == WindowKind.label && $0.name == hovered.label && $0.shown })
        {
            gone(hovered.label)
        }
        let consoles = windows.filter { $0.console != nil }
        let consoleNames = Set(consoles.map(\.name))
        texts = texts.filter { consoleNames.contains($0.key) }
        // A size a script gives a console the player pinched is set back to the player's
        for console in consoles { zooms.reported(console.name, size: ConsoleZoom.points(console.fontSize)) }
        // Typing the engine refused, kept to send again, gives way to a script's text unless the player is typing in
        // the box
        typing = typing.filter { name, _ in
            guard let box = state.textBoxes[name], !box.readOnly else { return false }
            return typedWhileIn.contains(name) || box.text == before[name]?.text
        }
    }

    public func windowText(_ window: String, text: WindowText) { texts[window] = text }
    public func mainArea(_ area: MainArea) { state.mainAreaChanged(area) }
    public func windowCommandLine(_ name: String, text: String) { commandLines[name] = text }
    public func buttonBars(_ bars: [ButtonBar]) { buttonBars = bars }
    public func commands(_ commands: [AddonCommandInfo]) { self.commands = commands }
    public func keyBindings(_ bindings: [KeyBinding]) { keyBindings = Set(bindings) }

    // MARK: What the player does

    public func showAnyway(_ package: String, _ shown: Bool) {
        if shown { shownAnyway.insert(package) } else { shownAnyway.remove(package) }
        preferences.setShownAnyway(shownAnyway, profile: profile)
    }

    /// Gives Mudlet's main window size, unless the engine has it already
    public func setMainWindowSize(_ size: Size) {
        wantedSize = size
        updateLargeWindow()
        engine.whenFree("main window") { [weak self] in
            guard let self, size != sentSize else { return }
            sentSize = (try? engine.setMainWindowSize(width: size.width, height: size.height)) != nil ? size : nil
        }
    }

    /// Tells Mudlet what its main window is drawn on, unless the engine knows already
    public func setMainWindowDevice(_ device: MainWindowDevice) {
        wantedDevice = device
        updateLargeWindow()
        engine.whenFree("device") { [weak self] in
            guard let self, device != sentDevice else { return }
            sentDevice = (try? engine.setMainWindowDevice(device)) != nil ? device : nil
        }
    }

    private func updateLargeWindow() {
        guard let size = wantedSize, let device = wantedDevice else { return largeWindow = false }
        largeWindow = !compactMainWindow(size, pixelScale: device.pixelScale)
    }

    /// Tells the engine where each user window is, as the layout placed them, unless it was told already
    public func place(_ placements: [String: Placement]) {
        engine.whenFree("placements") { [weak self] in
            guard let self else { return }
            for (name, placement) in placements where sentPlacements[name] != placement {
                let placed = try? engine.placeUserWindow(
                    name, geometry: placement.geometry, floating: placement.floating)
                sentPlacements[name] = placed != nil ? placement : nil
            }
        }
    }

    /// The close button of a docked user window: the engine hides it
    public func closeUserWindow(_ name: String) { try? engine.closeUserWindow(name) }

    /// A tap on the tab of an MXP frame's page: the engine brings it forward
    public func selectFrameTab(_ name: String) { try? engine.selectFrameTab(name) }

    /// Enter on a window's command line
    public func sendWindowCommandLine(_ name: String, text: String) {
        flushTyping()
        try? engine.sendWindowCommandLine(name, text: text)
    }

    public func commandLineShown(_ name: String) { commandLines[name] = nil }

    public func inputFocusTaken() { focusInput = false }

    /// The text box name has text typed in it that the engine has not been sent, or nothing for nil
    public func typing(_ name: String, _ text: String?) {
        typing[name] = text
        if entered.contains(name) { typedWhileIn.insert(name) }
    }

    /// Sends what the player has typed in a text box: the engine sets the box to it, and state holds what it keeps
    public func flushTyping(_ name: String) { send(name) }

    // Whether the engine took what was typed in the box; what it refused is kept to send again
    @discardableResult private func send(_ name: String) -> Bool {
        guard engine.isFree else {
            engine.whenFree("typing") { [weak self] in self?.flushTyping() }
            return false
        }
        guard let text = typing.removeValue(forKey: name), state.textBoxes[name]?.readOnly == false else { return false }
        guard let kept = try? engine.setTextBoxText(name, text: text) else {
            typing[name] = text
            return false
        }
        state.textBoxes[name]?.text = kept
        if entered.contains(name) { sentWhileIn.insert(name) }
        return true
    }

    /// What the player typed in the text box name that the engine refused, to be sent again, which the box is to show
    /// though a script's text is newer
    public func pendingTyping(_ name: String) -> String? { entered.contains(name) ? nil : typing[name] }

    /// The player is in the text box name, which a script's text no longer replaces until textBoxLeft
    public func textBoxEntered(_ name: String) {
        // Kept until the player leaves it, though the engine may not have described the box yet
        entered.insert(name)
        textAtEntry[name] = state.textBoxes[name]?.text
        typedWhileIn.remove(name)
    }

    /// The focus left the text box name: what the player typed is sent, and what the box is to show is returned: the
    /// text the engine keeps of it, or one a script set while the player was in it; nil to leave what shows, as for a
    /// box gone, or typing the engine refused, which is sent again with the next typing sent unless a script sets the
    /// box first
    public func textBoxLeft(_ name: String) -> String? {
        entered.remove(name)
        let before = textAtEntry.removeValue(forKey: name)
        let sentBefore = sentWhileIn.remove(name) != nil
        typedWhileIn.remove(name)
        let sent = send(name)
        let now = state.textBoxes[name]?.text
        return typing[name] == nil && (sent || sentBefore || now != before) ? now : nil
    }

    /// Sends what the player has typed in every text box, before what may run a script that reads them
    public func flushTyping() {
        for name in Array(typing.keys) { flushTyping(name) }
    }

    /// A tap on a button or menu entry of buttonBars
    public func pressButton(_ id: Int) {
        flushTyping()
        try? engine.pressButton(id)
    }

    /// A tap on one of the packages' commands
    public func activateCommand(_ id: Int) {
        flushTyping()
        try? engine.activateCommand(id)
    }

    /// A tap on a link in a label's text: a web link opens in the browser, the rest the engine follows, as Mudlet's
    /// GUI does a click on it; a prompt: link puts its text on the input line, which then takes the focus
    public func followLabelLink(_ label: String, href: String) {
        switch LabelLink(href) {
        case .web(let url):
            if let url = URL(string: url) { openWeb(url) }
        case .engine(let href):
            flushTyping()
            guard (try? engine.followLabelLink(label, href: href)) != nil else { return }
            if LabelLink(href).prompts { focusInput = true }
        }
    }

    /// A click of button (`PointerEvent.leftButton` or `rightButton`) at the middle of a label, as a screen reader's or
    /// a keyboard's press of it sends it: the pointer's entering, press and release, as Android's ScriptLabel.kt's
    /// click() does; not its leaving, which would start the closing of a Geyser nested menu the click opened. A
    /// click-through label takes none, as on the desktop
    public func click(_ label: ScriptWindowInfo, button: Int) {
        guard state.labels[label.name]?.clickThrough != true else { return }
        let middle = Point(x: Double(label.geometry.width) / 2, y: Double(label.geometry.height) / 2)
        flushTyping()
        func send(_ kind: PointerEvent.Kind, button: Int = 0, buttons: Int = 0) -> Bool {
            let event = PointerEvent(kind: kind, position: middle, button: button, buttons: buttons)
            return (try? engine.pointer(window: label.name, event: event)) != nil
        }
        guard send(.enter), send(.press, button: button, buttons: button) else { return }
        _ = send(.release, button: button)
    }

    /// The labels a finger or a mouse's button is down on
    @ObservationIgnored private var pressedLabels: Set<String> = []
    /// The label the mouse has entered and not left, and where on it the mouse was last
    @ObservationIgnored private var hovered: (label: String, at: Point)?
    @ObservationIgnored private var mouseDown = false
    @ObservationIgnored private var pointed = 0
    /// Whether a button lifted on the hovered label, whose hover has not come again
    @ObservationIgnored private var hoverOwed = false
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// The label whose tool tip shows, as a finger is held on it, till the next touch or the app takes it away
    public private(set) var toolTip: ToolTip?
    @ObservationIgnored private var toolTips = 0

    /// A label's tool tip shown, each time another, as its time starts again
    public struct ToolTip: Sendable, Hashable {
        public let label: String
        let time: Int
    }

    /// nil takes the one shown away
    public func showToolTip(_ label: String?) {
        toolTips += 1
        toolTip = label.map { ToolTip(label: $0, time: toolTips) }
    }

    /// Whether a window takes a tap where it is: any but a label that is neither a button nor has a link in its text
    public func takesTouches(_ window: ScriptWindowInfo) -> Bool {
        guard window.kind == WindowKind.label else { return true }
        guard let label = state.labels[window.name], !label.clickThrough else { return false }
        return label.accessibleButton || label.text.range(of: "href", options: .caseInsensitive) != nil
    }

    /// A finger's or a mouse's touch on a label, as `LabelTouch` gives it
    public func touch(_ label: String, _ events: [PointerEvent], mouse: Bool = false) {
        var events = events
        if state.labels[label]?.clickThrough == true {
            // Its script made it so as it was pressed: the button is let go all the same
            events = pressedLabels.contains(label) ? events.filter { $0.kind == .release } : []
        }
        // A script the press runs may read what the player typed
        if events.contains(where: { $0.button != 0 }) { flushTyping() }
        for event in events {
            switch event.kind {
            case .press, .doubleClick:
                pressedLabels.insert(label)
                showToolTip(nil)
            case .release: pressedLabels.remove(label)
            case .enter where mouse: enter(label, at: event.position)
            default: break
            }
            // The mouse's own is sent by then
            if event.kind != .enter || !mouse { point(label, event) }
        }
    }

    // MARK: The mouse over the labels

    /// How long the leaving of a label waits: a hover also ends as a button goes down, and a leave then would start the
    /// closing of the Geyser menu the click is about to open
    public static let leaveDelay = Duration.milliseconds(150)

    /// Whether the label has been told the mouse is over it
    public func isHovered(_ label: String) -> Bool { hovered?.label == label }

    /// The mouse, no button held, is on the label, as the desktop's label, which tracks it, gets it: enter and moves
    public func hover(_ label: String, at point: Point) {
        guard state.labels[label]?.clickThrough != true else { return }
        leaving?.cancel()
        hoverOwed = false
        guard isHovered(label) else {
            enter(label, at: point)
            return
        }
        guard hovered?.at != point else { return }
        hovered?.at = point
        self.point(label, PointerEvent(kind: .move, position: point))
    }

    /// The mouse went from the label, or a button of it went down there
    public func hoverEnded(_ label: String) {
        guard isHovered(label), !mouseDown else { return }
        leaving?.cancel()
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.leaveDelay)) != nil else { return }
            self?.leave()
        }
    }

    /// Once a leaving that waits is over, for tests
    public func left() async { await leaving?.value }

    /// The mouse, no button held, moved anywhere over the game. After a click the label's hover begins again only with a
    /// move on it, so of one straight off it no hover's end tells: the label is left, unless its hover comes meanwhile
    public func mouseMoved() {
        guard hoverOwed, let hovered else { return }
        hoverOwed = false
        hoverEnded(hovered.label)
    }

    /// A button of the mouse goes down on a label, or lifts, `inside` it or not: where it is still on it, the leaving is
    /// for the hover that comes again as it next moves, or for `mouseMoved`, or for the next label's entering
    public func mouseButton(_ label: String, down: Bool, inside: Bool = true) {
        mouseDown = down
        hoverOwed = !down && inside && isHovered(label)
        if down {
            leaving?.cancel()
        } else if !inside {
            hoverEnded(label)
        }
    }

    /// The label is drawn no more, by its script or as the player closes what it is in: the mouse over it is told so, as
    /// SwiftUI may not
    public func gone(_ label: String) {
        guard isHovered(label) else { return }
        mouseDown = false
        leave()
    }

    // One label is left before another is entered, as on the desktop
    private func enter(_ label: String, at point: Point) {
        leaving?.cancel()
        if hovered != nil { leave() }
        hovered = (label, point)
        self.point(label, PointerEvent(kind: .enter, position: point))
    }

    private func leave() {
        leaving?.cancel()
        guard let (label, point) = hovered else { return }
        hovered = nil
        hoverOwed = false
        self.point(label, PointerEvent(kind: .leave, position: point))
    }

    // In the order they come once the engine is free: a finger or button already down as it takes a map file still
    // moves and lifts, and the mouse leaves by itself
    private func point(_ label: String, _ event: PointerEvent) {
        pointed += 1
        engine.whenFree("pointer \(pointed)") { [engine] in try? engine.pointer(window: label, event: event) }
    }

    /// The link with that id in a console's text
    public func link(window: String, id: Int) -> ConsoleLink? {
        free() ? try? engine.link(window: window, id: id) : nil
    }

    /// Whether the engine can be asked now. While it cannot, a view that asked as it drew draws again once it can, as
    /// this reads timesFreed for it.
    private func free() -> Bool {
        if engine.isFree { return true }
        _ = timesFreed
        engine.whenFree("drawing") { [weak self] in self?.timesFreed &+= 1 }
        return false
    }

    /// As MainConsoleLinks.follow, for a link in a window's text
    public func followLink(window: String, id: Int, item: Int? = nil) -> Bool {
        flushTyping()
        do {
            try engine.followLink(window: window, id: id, item: item)
            return false
        } catch {
            return error.reason == UnsentLink.reason
        }
    }

    /// A label's image file at size (empty for its own), or a frame of an animated one, kept for the next time it is
    /// drawn; nil where the engine has none, which the label it is for asks for again (`retryImages(for:)`)
    public func image(_ path: String, size: Size = .zero, frame: Int? = nil, for label: String? = nil) -> PngImage? {
        let key = ImageKey(path: path, size: size, frame: frame)
        if let kept = images[key] {
            imageOrder.removeAll { $0 == key }
            imageOrder.append(key)
            return kept
        }
        guard free() else { return nil }
        guard let image = try? engine.image(path: path, size: size, frame: frame) else {
            if let label { missedAt[label] = windowsChanges }
            return nil
        }
        images[key] = image
        imageOrder.append(key)
        while imageOrder.count > Self.maxImages { images[imageOrder.removeFirst()] = nil }
        return image
    }

    private struct ImageKey: Hashable {
        var path: String
        var size: Size
        var frame: Int?
    }
}

/// Where the packages the player shows anyway are kept, for each profile: UserDefaults' "packageUiShown:" before the
/// profile's name in lower case, holding the packages' names, as Android's preference of the same name
public struct PackageInterfacePreferences: @unchecked Sendable {
    // UserDefaults is thread-safe, though not marked Sendable on every platform
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func key(profile: String) -> String { "packageUiShown:" + profile.lowercased() }

    public func shownAnyway(profile: String) -> Set<String> {
        Set(defaults.stringArray(forKey: Self.key(profile: profile)) ?? [])
    }

    public func setShownAnyway(_ packages: Set<String>, profile: String) {
        if packages.isEmpty {
            defaults.removeObject(forKey: Self.key(profile: profile))
        } else {
            defaults.set(packages.sorted(), forKey: Self.key(profile: profile))
        }
    }

    /// The profile is gone, and what was kept for it goes with it
    public func forget(profile: String) { defaults.removeObject(forKey: Self.key(profile: profile)) }
}
