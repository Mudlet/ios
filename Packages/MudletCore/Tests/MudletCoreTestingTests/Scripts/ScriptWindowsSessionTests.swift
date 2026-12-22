import Observation
import Synchronization
import Foundation
import MudletCore
import MudletCoreTesting
import Testing

// The script windows' model over the fake engine: what is sent once, the packages shown anyway, text boxes, label
// links and images
@MainActor @Suite struct ScriptWindowsSessionTests {
    let engine = FakeEngine()
    let defaults: UserDefaults
    let session: ScriptWindowsSession

    init() {
        defaults = UserDefaults(suiteName: "ScriptWindowsSessionTests-\(UUID().uuidString)")!
        session = ScriptWindowsSession(engine: engine, profile: "Achaea", preferences: PackageInterfacePreferences(defaults: defaults))
    }

    private func label(_ name: String, packages: [String] = [], mobile: Bool = true) -> ScriptWindowInfo {
        ScriptWindowInfo(name: name, kind: WindowKind.label, geometry: Rect(x: 0, y: 0, width: 10, height: 10), visible: true, shown: true, packages: packages, mobile: mobile)
    }

    @Test func aPackageShownAnywayIsDrawnAndKeptForTheProfile() {
        session.windows([label("hp", packages: ["GUI"], mobile: false)], labels: [], textBoxes: [])
        #expect(session.drawn.windows.isEmpty)
        session.showAnyway("GUI", true)
        #expect(session.drawn.windows.map(\.name) == ["hp"])
        #expect(defaults.stringArray(forKey: "packageUiShown:achaea") == ["GUI"], "under the name it has always had")
        let again = ScriptWindowsSession(engine: engine, profile: "ACHAEA", preferences: PackageInterfacePreferences(defaults: defaults))
        #expect(again.shownAnyway == ["GUI"])
        session.showAnyway("GUI", false)
        #expect(defaults.object(forKey: "packageUiShown:achaea") == nil)
    }

    @Test func theSwitchFollowsTheWindowsAndThePackagesShownAnyway() {
        #expect(!session.offersShowAnyway(PackageInfo(name: "GUI")))
        session.windows([label("hp", packages: ["GUI"], mobile: false)], labels: [], textBoxes: [])
        #expect(session.offersShowAnyway(PackageInfo(name: "GUI")))
        session.showAnyway("GUI", true)
        session.windows([], labels: [], textBoxes: [])
        #expect(session.offersShowAnyway(PackageInfo(name: "GUI")), "shown anyway, so it can be undone")
    }

    @Test func aLargeMainWindowDrawsEveryPackagesInterface() {
        session.windows([label("hp", packages: ["GUI"], mobile: false)], labels: [], textBoxes: [])
        session.setMainWindowDevice(MainWindowDevice(pixelScale: 1))
        session.setMainWindowSize(Size(width: 400, height: 800))
        #expect(!session.largeWindow)
        session.setMainWindowSize(Size(width: 1024, height: 768))
        #expect(session.largeWindow)
        #expect(session.drawn.windows.map(\.name) == ["hp"])
        #expect(engine.mainWindowSize == Size(width: 1024, height: 768))
    }

    @Test func aUserWindowsPlaceIsSentOnlyWhenItChanges() {
        let placement = Placement(0, 50, 200, 450, floating: false)
        session.place(["chat": placement])
        session.place(["chat": placement])
        session.place(["chat": Placement(0, 50, 200, 400, floating: false)])
        #expect(engine.calls.filter { $0.hasPrefix("placeUserWindow") } == ["placeUserWindow(chat, 0,50 200x450, false)", "placeUserWindow(chat, 0,50 200x400, false)"])
    }

    @Test func typingInATextBoxIsSentBeforeWhatMayRunAScript() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "")])
        session.typing("notes", "hello")
        session.typing("gone", "lost")
        session.pressButton(1)
        #expect(engine.calls.filter { $0.hasPrefix("setTextBoxText") } == ["setTextBoxText(notes, hello)"], "only a box the engine has")
        #expect(session.state.textBoxes["notes"]?.text == "hello", "the engine does not send it back")
    }

    @Test func aTextBoxLeftShowsWhatAScriptSetWhileThePlayerWasInIt() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        session.textBoxEntered("notes")
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "set by a script")])
        #expect(session.textBoxLeft("notes") == "set by a script", "nothing typed")
        #expect(engine.calls.filter { $0.hasPrefix("setTextBoxText") }.isEmpty)
        session.textBoxEntered("notes")
        session.typing("notes", "typed")
        #expect(session.textBoxLeft("notes") == "typed", "as the engine keeps it")
        session.textBoxEntered("gone")
        #expect(session.textBoxLeft("gone") == nil)
    }

    @Test func aTextBoxLeftKeepsWhatThePlayerTypedWhenTheEngineRefusesIt() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "a long note")
        #expect(session.textBoxLeft("notes") == nil, "the editor keeps it")
        session.textBoxEntered("notes")
        session.typing("notes", "a longer note")
        session.pressButton(1)
        #expect(session.textBoxLeft("notes") == nil, "though a button tried to send it first")
    }

    @Test func typingTheEngineRefusedIsNotSentOverWhatAScriptSetsLater() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "draft")
        #expect(session.textBoxLeft("notes") == nil)
        engine.refusesTextBoxText = false
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "Status: ok")])
        session.pressButton(1)
        #expect(engine.calls.filter { $0.hasPrefix("setTextBoxText") } == ["setTextBoxText(notes, draft)"], "once, refused")
        #expect(session.state.textBoxes["notes"]?.text == "Status: ok")
    }

    @Test func aTextBoxLeftShowsAScriptsTextAfterTypingSentFromItThoughTheSameAsAtEntry() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "")])
        session.textBoxEntered("notes")
        session.typing("notes", "hello")
        session.pressButton(1)
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "")])
        #expect(session.textBoxLeft("notes") == "", "the button's script emptied it")
    }

    @Test func typingTheEngineRefusedIsSentOnceItTakesIt() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "draft")
        #expect(session.textBoxLeft("notes") == nil)
        engine.refusesTextBoxText = false
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        session.pressButton(1)
        #expect(session.state.textBoxes["notes"]?.text == "draft", "what the box shows is what scripts read")
    }

    @Test func typingTheEngineRefusedIsWhatTheBoxShowsUntilAScriptSetsIt() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "draft")
        _ = session.textBoxLeft("notes")
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        #expect(session.pendingTyping("notes") == "draft", "shown again by a box drawn anew")
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "Status: ok")])
        #expect(session.pendingTyping("notes") == nil)
    }

    @Test func typingInABoxEnteredBeforeTheEngineDescribesItIsKept() {
        session.textBoxEntered("notes")
        session.typing("notes", "hi")
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "set by a script")])
        #expect(session.pendingTyping("notes") == nil, "the player is in it")
        #expect(session.textBoxLeft("notes") == "hi", "sent as the player leaves")
    }

    @Test func typingTheEngineRefusedIsNotSentToABoxMadeReadOnly() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "draft")
        _ = session.textBoxLeft("notes")
        engine.refusesTextBoxText = false
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old", readOnly: true)])
        session.pressButton(1)
        #expect(engine.calls.filter { $0.hasPrefix("setTextBoxText") } == ["setTextBoxText(notes, draft)"], "once, refused")
        #expect(session.pendingTyping("notes") == nil)
    }

    @Test func typingRefusedBeforeAVisitGivesWayToAScriptsTextSetDuringIt() {
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "old")])
        engine.refusesTextBoxText = true
        session.textBoxEntered("notes")
        session.typing("notes", "draft")
        _ = session.textBoxLeft("notes")
        engine.refusesTextBoxText = false
        session.textBoxEntered("notes")
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "notes", text: "Status: ok")])
        #expect(session.textBoxLeft("notes") == "Status: ok", "nothing typed in this visit")
        #expect(engine.calls.filter { $0.hasPrefix("setTextBoxText") } == ["setTextBoxText(notes, draft)"], "once, refused")
    }

    @Test func aWebLinkOpensInTheBrowserAndAPromptLinkFocusesTheInputLine() {
        var opened: [URL] = []
        session.openWeb = { opened.append($0) }
        session.followLabelLink("nav", href: " https://mudlet.org ")
        #expect(opened == [URL(string: "https://mudlet.org")!])
        session.followLabelLink("nav", href: "send:north")
        #expect(!session.focusInput)
        session.followLabelLink("nav", href: "prompt:say ")
        #expect(session.focusInput)
        #expect(engine.calls.filter { $0.hasPrefix("followLabelLink") } == ["followLabelLink(nav, send:north)", "followLabelLink(nav, prompt:say )"])
        session.inputFocusTaken()
        #expect(!session.focusInput)
    }

    @Test func aWindowsLinkRefusedForGmcpIsSaidToHaveSentNothing() {
        engine.links[3] = ConsoleLink(tooltip: "target the rat")
        #expect(!session.followLink(window: "main", id: 3))
        engine.gmcpLinks = [3]
        #expect(session.followLink(window: "main", id: 3))
    }

    @Test func aLabelsClickIsThePointerEnteringPressingAndReleasingAtItsMiddle() {
        var nav = label("nav")
        nav.geometry = Rect(x: 5, y: 7, width: 40, height: 21)
        session.click(nav, button: PointerEvent.rightButton)
        #expect(
            engine.calls.filter { $0.hasPrefix("pointer") } == [
                "pointer(nav, enter 20.0,10.5 0/0)", "pointer(nav, press 20.0,10.5 2/2)", "pointer(nav, release 20.0,10.5 2/0)",
            ], "and no leave, as on Android: a leave would start the close of a Geyser nested menu")
    }

    @Test func aLabelMadeClickThroughAsItIsPressedIsStillLetGo() {
        func pointers() -> [String] { engine.calls.filter { $0.hasPrefix("pointer") }.map { String($0.dropFirst(8).prefix(12)) } }
        session.windows([label("nav")], labels: [LabelInfo(name: "nav", accessibleButton: true)], textBoxes: [])
        #expect(session.takesTouches(label("nav")))
        session.touch("nav", [PointerEvent(kind: .press, button: 2, buttons: 2)])
        session.windows([label("nav")], labels: [LabelInfo(name: "nav", clickThrough: true, accessibleButton: true)], textBoxes: [])
        #expect(!session.takesTouches(label("nav")))
        session.touch("nav", [PointerEvent(kind: .move, buttons: 2), PointerEvent(kind: .release, button: 2)])
        session.touch("nav", [PointerEvent(kind: .press, button: 1, buttons: 1), PointerEvent(kind: .release, button: 1)])
        #expect(pointers() == ["nav, press 0", "nav, release"])
    }

    private var pointers: [String] {
        engine.calls.filter { $0.hasPrefix("pointer(") }.map { call in
            call.dropFirst(8).split(separator: " ").prefix(2).joined(separator: " ")
        }
    }

    @Test func theMouseLeavesOneLabelBeforeItEntersTheNext() async throws {
        session.windows([label("a"), label("b")], labels: [LabelInfo(name: "a"), LabelInfo(name: "b")], textBoxes: [])
        session.hover("a", at: Point(x: 1, y: 1))
        session.hover("a", at: Point(x: 1, y: 1))
        session.hover("a", at: Point(x: 2, y: 1))
        session.hoverEnded("a")
        session.hover("b", at: Point(x: 1, y: 1))
        #expect(pointers == ["a, enter", "a, move", "a, leave", "b, enter"])
        // It leaves a moment after the hover's end, and not again
        session.hoverEnded("b")
        #expect(pointers.count == 4)
        await session.left()
        #expect(pointers.dropFirst(4) == ["b, leave"])
    }

    @Test func aClickDoesNotLeaveTheLabelTheMouseIsOn_norEnterItAgain() async throws {
        session.windows([label("a")], labels: [LabelInfo(name: "a")], textBoxes: [])
        var touch = LabelTouch()
        session.hover("a", at: .zero)
        session.mouseButton("a", down: true)
        session.hoverEnded("a")
        session.touch("a", touch.down(at: .zero, time: .zero, mouse: true, entered: session.isHovered("a")), mouse: true)
        await session.left()
        session.touch("a", touch.up(), mouse: true)
        session.mouseButton("a", down: false)
        #expect(pointers == ["a, enter", "a, press", "a, release"])
        // Lifted out of it, the mouse has left
        session.mouseButton("a", down: true)
        session.mouseButton("a", down: false, inside: false)
        await session.left()
        #expect(pointers.last == "a, leave")
    }

    // Clicked, and the mouse then flicked off it in one move: no hover begins again on the label, to end
    @Test func aLabelClickedIsLeftByAMoveStraightOffIt() async {
        session.windows([label("a")], labels: [LabelInfo(name: "a")], textBoxes: [])
        session.hover("a", at: .zero)
        session.mouseMoved()
        await session.left()
        #expect(pointers == ["a, enter"], "it is on the label")
        session.mouseButton("a", down: true)
        session.hoverEnded("a")
        session.mouseMoved()
        session.mouseButton("a", down: false)
        await session.left()
        #expect(pointers == ["a, enter"], "nor does the click leave it")
        // A move on the label is told both of the game's hover and of its own, in either order
        session.mouseMoved()
        session.hover("a", at: Point(x: 1, y: 0))
        session.mouseMoved()
        await session.left()
        #expect(pointers == ["a, enter", "a, move"])
        session.mouseButton("a", down: true)
        session.mouseButton("a", down: false)
        session.mouseMoved()
        session.mouseMoved()
        await session.left()
        #expect(pointers == ["a, enter", "a, move", "a, leave"])
    }

    @Test func aLabelHiddenOrMadeClickThroughUnderTheMouseIsLeft() async throws {
        session.windows([label("a"), label("b")], labels: [LabelInfo(name: "a"), LabelInfo(name: "b")], textBoxes: [])
        session.hover("a", at: .zero)
        session.windows([label("b")], labels: [LabelInfo(name: "b")], textBoxes: [])
        #expect(pointers == ["a, enter", "a, leave"])
        session.hover("b", at: .zero)
        session.windows([label("b")], labels: [LabelInfo(name: "b", clickThrough: true)], textBoxes: [])
        session.hover("b", at: Point(x: 3, y: 0))
        session.hoverEnded("b")
        await session.left()
        #expect(pointers.dropFirst(2) == ["b, enter", "b, leave"])
    }

    // By its script, or by the app, as what it is in closes
    @Test(arguments: [true, false])
    func theNextLabelIsLeftAfterOneThatWentAsAButtonWasHeldOnIt(byItsScript: Bool) async throws {
        session.windows([label("a"), label("b")], labels: [LabelInfo(name: "a"), LabelInfo(name: "b")], textBoxes: [])
        session.hover("a", at: .zero)
        session.mouseButton("a", down: true)
        if byItsScript {
            session.windows([label("b")], labels: [LabelInfo(name: "b")], textBoxes: [])
        } else {
            session.gone("b")
            session.gone("a")
        }
        // Its view went before the button lifted, so nothing says that it did
        session.hover("b", at: .zero)
        session.hoverEnded("b")
        await session.left()
        #expect(pointers == ["a, enter", "a, leave", "b, enter", "b, leave"])
    }

    @Test func theNextTouchPutsALabelsToolTipAway() {
        session.windows([label("a")], labels: [LabelInfo(name: "a")], textBoxes: [])
        session.showToolTip("a")
        let first = session.toolTip
        session.showToolTip("a")
        #expect(session.toolTip != first, "shown again, for as long")
        session.touch("a", [PointerEvent(kind: .release, button: 2)])
        #expect(session.toolTip?.label == "a")
        session.touch("a", [PointerEvent(kind: .press, button: 1, buttons: 1)])
        #expect(session.toolTip == nil)
    }

    @Test func aLabelTakesTapsAsAButtonOrForItsLinks_andAnyOtherWindowDoes() {
        session.windows(
            [label("link"), label("words")],
            labels: [LabelInfo(name: "link", text: "<A HREF='send:news'>News</A>"), LabelInfo(name: "words", text: "HP")],
            textBoxes: [])
        #expect(session.takesTouches(label("link")))
        #expect(!session.takesTouches(label("words")))
        #expect(session.takesTouches(ScriptWindowInfo(name: "box", kind: WindowKind.scrollBox)))
    }

    @Test func anImageNotYetThereIsAskedForAgainAtTheNextChangeOfTheWindows() {
        #expect(session.retryImages(for: "hp") == nil)
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        let first = session.retryImages(for: "hp")
        #expect(first != nil, "a label that drew none draws again, as a QLabel asks for a missing image at each paint")
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        let second = session.retryImages(for: "hp")
        #expect(second != first)
        #expect(session.image("hp.png", for: "hp") == nil)
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        #expect(session.image("hp.png", for: "hp") != nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        let third = session.retryImages(for: "hp")
        #expect(third != second, "once more, as another copy may have missed it at that change")
        #expect(session.image("hp.png", for: "hp") != nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") == third, "nothing missed since, so it draws again no more")
    }

    @Test func aFingerHeldAsAMapFileBeginsIsLiftedOnceItEnds() async throws {
        let map = FakeMapSession()
        map.holdsFiles = true
        engine.map = map
        session.windows([label("a")], labels: [LabelInfo(name: "a")], textBoxes: [])
        session.touch("a", [PointerEvent(kind: .press, position: .zero, button: 1, buttons: 1)])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("held-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try engine.loadMapFile(file.path) { _ in }
        session.touch("a", [PointerEvent(kind: .move, position: Point(x: 1, y: 0), button: 0, buttons: 1)])
        session.touch("a", [PointerEvent(kind: .release, position: Point(x: 1, y: 0), button: 1, buttons: 0)])
        #expect(pointers == ["a, press"])
        map.releaseFile()
        #expect(pointers == ["a, press", "a, move", "a, release"])
    }

    @Test func theMouseLeavesALabelOnceTheEngineHasNoMapFile() async throws {
        let map = FakeMapSession()
        map.holdsFiles = true
        engine.map = map
        session.windows([label("a")], labels: [LabelInfo(name: "a")], textBoxes: [])
        session.hover("a", at: .zero)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("held-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try engine.loadMapFile(file.path) { _ in }
        session.hoverEnded("a")
        await session.left()
        #expect(pointers == ["a, enter"])
        map.releaseFile()
        #expect(pointers == ["a, enter", "a, leave"])
    }

    // Asked for then, it would hold the main thread until the file is loaded
    @Test func anImageAndTypingWaitWhileTheEngineHasAMapFile() throws {
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        let map = FakeMapSession()
        map.holdsFiles = true
        engine.map = map
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("held-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try engine.loadMapFile(file.path) { _ in }
        session.windows([], labels: [], textBoxes: [TextBoxInfo(name: "note", text: "")])
        session.typing("note", "typed")
        session.flushTyping("note")
        #expect(!engine.calls.contains { $0.hasPrefix("setTextBoxText") })
        let drawsAgain = Mutex(false)
        withObservationTracking {
            #expect(session.image("hp.png", for: "hp") == nil)
        } onChange: {
            drawsAgain.withLock { $0 = true }
        }
        #expect(!engine.calls.contains("image(hp.png)"))
        map.releaseFile()
        #expect(drawsAgain.withLock { $0 })
        #expect(session.image("hp.png", for: "hp") != nil)
        #expect(engine.calls.contains("setTextBoxText(note, typed)"))
    }

    @Test func aLabelStillMissingAnImageDrawsAgainAfterTwoChangesBeforeItRedraws() {
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") != nil, "it has not drawn again yet, so it has not asked again")
    }

    @Test func anImageNoLabelAsksForAgainIsNoLongerMissing() {
        #expect(session.image("gone.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        let retried = session.retryImages(for: "hp")
        #expect(retried != nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") == retried, "it draws again for it only while it asks for it")
    }

    @Test func eachWindowDrawingALabelIsToldToDrawItAgain() {
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        let first = session.retryImages(for: "hp")
        #expect(first != nil)
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        #expect(session.image("hp.png", for: "hp") != nil, "the first window's copy finds it")
        #expect(session.retryImages(for: "hp") == first, "an iPad's other window draws the same label, and needs it too")
    }

    @Test func aWindowThatDrewNoneSinceTheRetryDrawsAgainAfterAnotherFoundIt() {
        session.windows([label("hp")], labels: [], textBoxes: [])
        let otherWindows = session.retryImages(for: "hp")
        _ = session.retryImages(for: "hp")
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") != nil, "one window's copy draws again")
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        #expect(session.image("hp.png", for: "hp") != nil, "and finds it")
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(
            session.retryImages(for: "hp") != otherWindows,
            "an iPad's other window, not drawn at the retry, last drew without it")
    }

    @Test func aWindowThatMissedWhatAnotherFoundAtTheSameChangeDrawsAgain() {
        session.windows([label("hp")], labels: [], textBoxes: [])
        let missed = session.retryImages(for: "hp")
        #expect(session.image("hp.png", for: "hp") == nil)
        _ = session.retryImages(for: "hp")
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        #expect(session.image("hp.png", for: "hp") != nil, "an iPad's other window, drawn later, finds it")
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") != missed, "the window that missed it draws again")
    }

    @Test func aLabelThatLeavesAndComesBackStillDrawsAgainForWhatItMissed() {
        session.windows([label("hp")], labels: [], textBoxes: [])
        let missed = session.retryImages(for: "hp")
        #expect(session.image("hp.png", for: "hp") == nil)
        session.windows([], labels: [], textBoxes: [])
        session.windows([label("hp")], labels: [], textBoxes: [])
        _ = session.retryImages(for: "hp")
        engine.images["hp.png"] = PngImage(size: Size(width: 1, height: 1))
        #expect(session.image("hp.png", for: "hp") != nil, "an iPad's other window finds it")
        session.windows([label("hp")], labels: [], textBoxes: [])
        #expect(
            session.retryImages(for: "hp") != missed, "a window not drawn while it was gone last drew without it")
    }

    @Test func onlyTheLabelMissingAnImageDrawsAgainForIt() {
        #expect(session.image("typo.png", for: "hp") == nil)
        #expect(session.image("bar.png") == nil, "a button bar's is no label's")
        session.windows([label("hp"), label("mp")], labels: [], textBoxes: [])
        #expect(session.retryImages(for: "hp") != nil)
        #expect(session.retryImages(for: "mp") == nil, "a label that missed none is drawn from its own info alone")
    }

    @Test func aClickWhosePressIsRefusedIsNotReleased() {
        engine.refusedPointer = [.press]
        session.click(label("nav"), button: PointerEvent.leftButton)
        #expect(engine.calls.filter { $0.hasPrefix("pointer(nav") } == ["pointer(nav, enter 5.0,5.0 0/0)"])
    }

    @Test func aClickThroughLabelTakesNoClick() {
        session.windows([label("nav")], labels: [LabelInfo(name: "nav", clickThrough: true, accessibleButton: true)], textBoxes: [])
        session.click(label("nav"), button: PointerEvent.leftButton)
        #expect(!engine.calls.contains { $0.hasPrefix("pointer") })
    }

    @Test func anImageIsAskedForOnceAndTheOldestLetGo() {
        engine.images["a.png"] = PngImage(png: Data([1]), size: Size(width: 1, height: 1))
        #expect(session.image("a.png") != nil)
        #expect(session.image("a.png") != nil)
        #expect(session.image("missing.png") == nil)
        #expect(engine.calls.filter { $0 == "image(a.png)" }.count == 1)
        for n in 0..<ScriptWindowsSession.maxImages {
            engine.images["\(n).png"] = PngImage(png: Data([2]), size: Size(width: 1, height: 1))
            _ = session.image("\(n).png")
        }
        _ = session.image("a.png")
        #expect(engine.calls.filter { $0 == "image(a.png)" }.count == 2, "let go once more were kept")
    }

    @Test func aConsolesTextGoesWithIt() {
        let console = ScriptWindowInfo(name: "chat", kind: WindowKind.miniConsole, console: .init())
        session.windows([console], labels: [], textBoxes: [])
        session.windowText("chat", text: WindowText(lineCount: 1, rows: [.init(text: "hi")]))
        #expect(session.texts["chat"]?.rows.first?.text == "hi")
        session.windows([], labels: [], textBoxes: [])
        #expect(session.texts.isEmpty)
        session.windowCommandLine("chat", text: "say ")
        #expect(session.commandLines["chat"] == "say ")
        session.commandLineShown("chat")
        #expect(session.commandLines.isEmpty)
    }
}

// Reading an image as a view's body does draws nothing again: the cache it fills is not observed
@MainActor @Suite struct ScriptWindowsSessionObservationTests {
    @Test func readingAnImageChangesNothingObserved() {
        let engine = FakeEngine()
        engine.images["a.png"] = PngImage(png: Data([1]), size: Size(width: 1, height: 1))
        let session = ScriptWindowsSession(engine: engine, profile: "p", preferences: PackageInterfacePreferences(defaults: UserDefaults(suiteName: "obs-\(UUID().uuidString)")!))
        let changed = Mutex(false)
        withObservationTracking {
            _ = session.image("a.png")
        } onChange: {
            changed.withLock { $0 = true }
        }
        _ = session.image("b.png")
        engine.images["c.png"] = PngImage(png: Data([2]), size: Size(width: 1, height: 1))
        _ = session.image("c.png")
        #expect(!changed.withLock { $0 })
    }
}

// The sizes the player pinches consoles to, through the session
extension ScriptWindowsSessionTests {
    private func console(_ name: String, points: Double) -> ScriptWindowInfo {
        ScriptWindowInfo(name: name, kind: "miniConsole", fontSize: points, console: ScriptWindowInfo.Console(columns: 40, rows: 10))
    }

    // The player's size goes to the engine as a script's setFontSize() would, and a script's later size gives way to it
    @Test func aScriptsSizeGivesWayToThePlayersPinch() {
        let session = ScriptWindowsSession(engine: engine, profile: "Achaea", preferences: PackageInterfacePreferences(defaults: defaults), zoomStore: defaults)
        session.windows([console("chat", points: 10)], labels: [], textBoxes: [])
        session.zooms.choose("chat", size: 14, reported: 10)
        #expect(engine.luaRun == [ConsoleZoom.setFontSizeLua("chat", size: 14)])
        session.windows([console("chat", points: 14)], labels: [], textBoxes: [])
        session.windows([console("chat", points: 9)], labels: [], textBoxes: [])
        #expect(engine.luaRun.last == ConsoleZoom.setFontSizeLua("chat", size: 14), "set back to the player's")
        #expect(engine.luaRun.count == 2)
        #expect(defaults.string(forKey: "consoleZoom:achaea:chat") == "14,9")
    }

    // A size that did not reach the engine is not awaited, so the console's next report sends it again
    @Test func aSizeThatDidNotReachTheEngineIsSentAgain() {
        let session = ScriptWindowsSession(engine: engine, profile: "Achaea", preferences: PackageInterfacePreferences(defaults: defaults), zoomStore: defaults)
        engine.luaReaches = false
        session.zooms.choose("chat", size: 14, reported: 10)
        engine.luaReaches = true
        session.windows([console("chat", points: 10)], labels: [], textBoxes: [])
        #expect(engine.luaRun == Array(repeating: ConsoleZoom.setFontSizeLua("chat", size: 14), count: 2))
    }
}
