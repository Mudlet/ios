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
