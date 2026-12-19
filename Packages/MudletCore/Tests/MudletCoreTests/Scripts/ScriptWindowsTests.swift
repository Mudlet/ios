import Testing

@testable import MudletCore

private func window(
    _ name: String, _ kind: String = WindowKind.miniConsole, parent: String = "", parentKind: String = "", x: Int = 0,
    y: Int = 0, w: Int = 100, h: Int = 100, packages: [String] = [], mobile: Bool = true
) -> ScriptWindowInfo {
    ScriptWindowInfo(
        name: name, kind: kind, parent: parent, parentKind: parentKind, geometry: Rect(x: x, y: y, width: w, height: h),
        visible: true, shown: true, packages: packages, mobile: mobile)
}

private func area(_ x: Int = 0, _ y: Int = 0, _ w: Int = 800, _ h: Int = 600, looks: [MainArea.Look] = []) -> MainArea {
    MainArea(size: Size(width: 800, height: 600), grid: Size(width: 80, height: 30), textRect: Rect(x: x, y: y, width: w, height: h), looks: looks)
}

private func border(_ look: String, _ packages: String..., mobile: Bool = false) -> MainArea.Look {
    MainArea.Look(look: look, packages: packages, mobile: mobile)
}

private func names(_ state: ScriptWindows) -> [String] { state.windows.map(\.name) }

// Which packages' interfaces are drawn on a phone: Android's PackageUiTest
@Suite struct PackageInterfacesTests {
    @Test func aMapperAPackageMadeStaysWithWhatHoldsIt() {
        let state = ScriptWindows(windows: [
            window("frame", WindowKind.label, packages: ["GUI"], mobile: false),
            window("map", WindowKind.mapper, parent: "frame", parentKind: WindowKind.label, packages: ["GUI"], mobile: false),
            window("chat", parent: "frame", parentKind: WindowKind.label, packages: ["GUI"], mobile: false),
        ])
        #expect(state.drawn(shownAnyway: []).windows.map(\.name) == ["frame", "map"])
    }

    @Test func anUndeclaredPackagesWindowsAreLeftOutAndTheRestDrawn() {
        let state = ScriptWindows(windows: [
            window("hp", WindowKind.label, packages: ["GUI"], mobile: false),
            window("chat", packages: ["Chat"]),
            window("mine", WindowKind.label),
            window("map", WindowKind.mapper),
            // No package made it, so none could show it
            window("odd", WindowKind.label, mobile: false),
        ])
        #expect(names(state.drawn(shownAnyway: [])) == ["chat", "mine", "map", "odd"])
    }

    @Test func nothingLeftOutIsTheSameState() {
        let state = ScriptWindows(windows: [window("chat", packages: ["Chat"]), window("mine")], mainArea: area())
        #expect(state.drawn(shownAnyway: []) == state)
    }

    @Test func thePlayerShowsAPackageAnyway() {
        let state = ScriptWindows(windows: [
            window("hp", WindowKind.label, packages: ["GUI"], mobile: false),
            window("both", WindowKind.label, packages: ["GUI", "Lib"], mobile: false),
        ])
        #expect(names(state.drawn(shownAnyway: ["GUI"])) == ["hp", "both"])
        #expect(names(state.drawn(shownAnyway: ["Lib"])) == ["both"], "one of the packages that made it is enough")
    }

    @Test func whatAWindowLeftOutHoldsGoesWithIt() {
        let state = ScriptWindows(windows: [
            window("frame", WindowKind.userWindow, packages: ["GUI"], mobile: false),
            window("inner", WindowKind.label, parent: "frame", parentKind: WindowKind.userWindow, packages: ["GUI"], mobile: false),
            window("mine", WindowKind.label, parent: "inner", parentKind: WindowKind.label),
            window("frame", WindowKind.commandLine, parent: "frame", parentKind: WindowKind.userWindow, packages: ["GUI"], mobile: false),
            window("other", WindowKind.label),
        ])
        #expect(names(state.drawn(shownAnyway: [])) == ["other"])
    }

    @Test func aMapperOrAWindowDrawnForItsOwnPackageKeepsWhatHoldsIt() {
        let state = ScriptWindows(windows: [
            window("box", WindowKind.scrollBox, packages: ["GUI"], mobile: false),
            window("pane", WindowKind.label, parent: "box", parentKind: WindowKind.scrollBox, packages: ["GUI"], mobile: false),
            window("map", WindowKind.mapper, parent: "pane", parentKind: WindowKind.label),
            window("deco", WindowKind.label, parent: "box", parentKind: WindowKind.scrollBox, packages: ["GUI"], mobile: false),
            window("holder", WindowKind.userWindow, packages: ["GUI"], mobile: false),
            window("gauge", WindowKind.label, parent: "holder", parentKind: WindowKind.userWindow, packages: ["Gauges"]),
            window("shell", WindowKind.userWindow, packages: ["GUI"], mobile: false),
            // The profile's own keeps nothing: code compiled from a string is the profile's too
            window("mine", WindowKind.label, parent: "shell", parentKind: WindowKind.userWindow),
        ])
        #expect(names(state.drawn(shownAnyway: [])) == ["box", "pane", "map", "holder", "gauge"])
    }

    @Test func theStarterUIStandsAsideForAnInterfaceThePlayerShowsAnyway() {
        let looks = [border("borderRight", starterUI, mobile: true), border("borderTop", "GUI")]
        let state = ScriptWindows(
            windows: [
                window("dock", WindowKind.label, x: 600, y: 0, w: 200, h: 600, packages: [starterUI]),
                window("section", WindowKind.label, parent: "dock", parentKind: WindowKind.label, packages: [starterUI]),
                window("map", WindowKind.mapper, parent: "section", parentKind: WindowKind.label),
                window("top", WindowKind.label, x: 0, y: 0, w: 600, h: 40, packages: ["GUI"], mobile: false),
                window("mine", WindowKind.label),
            ],
            mainArea: area(0, 40, 600, 560, looks: looks))
        let leftOut = state.drawn(shownAnyway: [])
        #expect(names(leftOut) == ["dock", "section", "map", "mine"])
        #expect(leftOut.mainArea == area(0, 0, 600, 600, looks: looks))
        let shown = state.drawn(shownAnyway: ["GUI"])
        #expect(names(shown) == ["top", "mine"], "as on the desktop, its map goes with it")
        #expect(shown.mainArea == area(0, 40, 800, 560, looks: looks))
        #expect(state.drawn(shownAnyway: ["Gone"]) == leftOut, "a package shown anyway that draws nothing leaves it be")
    }

    @Test func onALargeWindowEveryPackagesInterfaceIsDrawnAndTheStarterUIStandsAside() {
        let looks = [border("borderRight", starterUI, mobile: true), border("borderTop", "GUI")]
        let state = ScriptWindows(
            windows: [
                window("dock", WindowKind.label, x: 600, y: 0, w: 200, h: 600, packages: [starterUI]),
                window("top", WindowKind.label, x: 0, y: 0, w: 600, h: 40, packages: ["GUI"], mobile: false),
                window("chat", WindowKind.label, packages: ["Chat"]),
                window("mine", WindowKind.label),
            ],
            mainArea: area(0, 40, 600, 560, looks: looks))
        let large = state.drawn(shownAnyway: [], largeWindow: true)
        #expect(names(large) == ["top", "chat", "mine"])
        #expect(large.mainArea == area(0, 40, 800, 560, looks: looks))
        #expect(state.drawn(shownAnyway: ["GUI"], largeWindow: true) == large)
        #expect(names(state.drawn(shownAnyway: [])) == ["dock", "chat", "mine"])
    }

    @Test func aLargeWindowWithOnlyDeclaredInterfacesKeepsTheStarterUI() {
        let state = ScriptWindows(windows: [window("dock", WindowKind.label, packages: [starterUI]), window("chat", packages: ["Chat"])])
        #expect(state.drawn(shownAnyway: [], largeWindow: true) == state)
    }

    @Test func aMainWindowIsCompactAsMudletReadsItsSizeClasses() {
        #expect(!compactMainWindow(Size(width: 600, height: 480), pixelScale: 1))
        #expect(compactMainWindow(Size(width: 599, height: 900), pixelScale: 1))
        #expect(compactMainWindow(Size(width: 1200, height: 479), pixelScale: 1))
        #expect(!compactMainWindow(Size(width: 1200, height: 960), pixelScale: 2))
        #expect(compactMainWindow(Size(width: 1199, height: 960), pixelScale: 2))
        #expect(compactMainWindow(Size(width: 600, height: 480), pixelScale: 1.25))
    }

    @Test func theUndeclaredInterfacesNameThePackagesOfWhatIsLeftOut() {
        let state = ScriptWindows(
            windows: [window("hp", WindowKind.label, packages: ["GUI", "Lib"], mobile: false), window("chat", packages: ["Chat"]), window("mine")],
            mainArea: area(0, 40, 800, 560, looks: [border("borderTop", "Frame"), border("appStyleSheet", "Theme", mobile: true)]))
        #expect(state.undeclaredInterfaces == ["GUI", "Lib", "Frame"])
        #expect(ScriptWindows().undeclaredInterfaces.isEmpty)
    }

    // Android's PackagesScreen: the switch shows under an installed package while it is left out, or shown anyway
    @Test func theSwitchIsOfferedForAPackageLeftOutOrShownAnyway() {
        let state = ScriptWindows(
            windows: [window("hp", WindowKind.label, packages: ["GUI"], mobile: false), window("chat", packages: ["Chat"])],
            mainArea: area(0, 40, 800, 560, looks: [border("borderTop", "Frame")]))
        #expect(state.offersShowAnyway(PackageInfo(name: "GUI"), shownAnyway: []))
        #expect(state.offersShowAnyway(PackageInfo(name: "Frame"), shownAnyway: []), "a border of its is left out")
        #expect(state.offersShowAnyway(PackageInfo(name: "GUI"), shownAnyway: ["GUI"]))
        #expect(state.offersShowAnyway(PackageInfo(name: "Gone"), shownAnyway: ["Gone"]), "shown anyway, so it can be undone")
        #expect(!state.offersShowAnyway(PackageInfo(name: "Chat"), shownAnyway: []), "it draws only what fits a phone")
        #expect(!state.offersShowAnyway(PackageInfo(name: "Triggers"), shownAnyway: []), "it draws nothing")
        #expect(!state.offersShowAnyway(PackageInfo(name: "GUI", mobile: true), shownAnyway: ["GUI"]), "it declares a fit")
    }

    @Test func aBorderLeftOutGivesItsStripToTheConsole() {
        let looks = ["borderTop", "borderBottom", "borderLeft", "borderRight"].map { border($0, "GUI") }
        let state = ScriptWindows(mainArea: area(100, 40, 600, 500, looks: looks))
        #expect(state.drawn(shownAnyway: []).mainArea == area(0, 0, 800, 600, looks: looks))
        #expect(state.drawn(shownAnyway: ["GUI"]) == state)
    }

    @Test func aDeclaredBorderOrOneThePlayerShowsStays() {
        let looks = [border("borderTop", "GUI", mobile: true), border("borderLeft", "Frame"), border("borderRight", "Lib")]
        let state = ScriptWindows(mainArea: area(100, 40, 600, 560, looks: looks))
        #expect(state.drawn(shownAnyway: ["Lib"]).mainArea == area(0, 40, 700, 560, looks: looks))
    }

    @Test func aBorderLeftOutStopsAtAWindowDrawnInIt() {
        let looks = [border("borderTop", "GUI"), border("borderRight", "GUI")]
        let state = ScriptWindows(
            windows: [
                window("gauges", WindowKind.label, x: 0, y: 0, w: 300, h: 25, packages: ["Gauges"]),
                window("frame", WindowKind.label, x: 0, y: 25, w: 800, h: 15, packages: ["GUI"], mobile: false),
                window("side", WindowKind.mapper, x: 750, y: 100, w: 50, h: 50),
            ],
            mainArea: area(0, 40, 700, 560, looks: looks))
        let drawn = state.drawn(shownAnyway: [])
        #expect(names(drawn) == ["gauges", "side"])
        #expect(drawn.mainArea == area(0, 25, 750, 575, looks: looks))
    }
}

// Gauges, label links, tabs and command lines among the windows: Android's ScriptWindowsTest and LabelLinkTest
@Suite struct ScriptWindowsTests {
    @Test func aGaugeIsItsThreeLabelsWithTheFrontsShareOfTheBackAsItsValue() {
        let back = window("hp_back", WindowKind.label, x: 10, y: 10, w: 200, h: 20)
        let front = window("hp_front", WindowKind.label, x: 10, y: 10, w: 50, h: 20)
        let text = window("hp_text", WindowKind.label, x: 10, y: 10, w: 200, h: 20)
        let gauge = ScriptWindows(windows: [back, front, text, window("other", WindowKind.label)]).gauges["hp_back"]
        #expect(gauge?.name == "hp")
        #expect(gauge?.value == 0.25)
        #expect(gauge?.percent == 25)
        #expect(gauge?.parts == [back.key, front.key, text.key])

        let vertical = Gauge.of([window("mp_back", WindowKind.label, w: 24, h: 100), window("mp_front", WindowKind.label, x: 2, y: 62, w: 20, h: 36)])
        #expect(abs((vertical["mp_back"]?.value ?? 0) - 0.36) < 1e-6, "vertical, inset by the back's margins: the height decides")
        #expect(vertical["mp_back"]?.text == nil)

        var hidden = front
        hidden.shown = false
        #expect(Gauge.of([back, hidden])["hp_back"]?.value == 0, "a hidden front is empty")
        var elsewhere = front
        elsewhere.parent = "box"
        elsewhere.parentKind = WindowKind.label
        #expect(Gauge.of([back, elsewhere]).isEmpty, "a front in another parent is no gauge")
        #expect(Gauge.of([front, text]).isEmpty)
        var console = back
        console.kind = WindowKind.miniConsole
        #expect(Gauge.of([console, front]).isEmpty)
    }

    @Test func aGaugesPercentRoundsAsAndroidsFloatDoes() {
        // 29 of 200 is 14.5 percent in Float, as Kotlin works it out and rounds to 15, but 14.4999... in Double
        let back = window("hp_back", WindowKind.label, w: 200, h: 20)
        let front = window("hp_front", WindowKind.label, w: 29, h: 20)
        #expect(Gauge.of([back, front])["hp_back"]?.percent == 15)
    }

    @Test func theEngineFollowsEachLinkButAWebOne() {
        for href in ["send:north ", "prompt:say ", "echo('hi')", "mailto:a@b.c", " SEND:x", "tel:go()", "http", "HTTPS", ":http:x"] {
            #expect(LabelLink(href) == .engine(href), "as the label's text gives it, its whitespace kept")
        }
        #expect(LabelLink(" https://mudlet.org ") == .web("https://mudlet.org"))
        #expect(LabelLink("HTTP://mudlet.org") == .web("HTTP://mudlet.org"))
        #expect(LabelLink("http:x") == .web("http:x"))
        #expect(LabelLink("\u{85}https://x") == .web("https://x"), "U+0085 is whitespace to Qt")
        #expect(LabelLink("\u{1C}https://x") == .engine("\u{1C}https://x"), "U+001C is not")
    }

    @Test func aPromptLinkIsReadAsTheEngineReadsIt() {
        for href in ["prompt:say ", " PROMPT:say", "\u{85}Prompt:", "prompt:send:x"] {
            #expect(LabelLink(href).prompts, "\(href)")
        }
        for href in ["send:prompt:x", "prompt", ":prompt:x", "\u{1C}prompt:x", "prompts:x", "echo('prompt:')", "https://prompt"] {
            #expect(!LabelLink(href).prompts, "\(href)")
        }
    }

    @Test func anMXPFramesTabTitleAndAConsolesCommandLineAreFound() {
        var header = window("main", WindowKind.mxpFrame)
        header.frameTabs = .init(pages: ["main", "chat"], titles: ["Main", "Chat"], current: 0)
        let page = window("chat", WindowKind.mxpFrame)
        let console = window("box")
        let line = window("box", WindowKind.commandLine, parent: "box", parentKind: WindowKind.miniConsole)
        let state = ScriptWindows(windows: [header, page, console, line])
        #expect(state.tabTitle(of: page) == "Chat")
        #expect(state.tabTitle(of: console) == nil)
        #expect(state.commandLine(of: console) == line)
        #expect(state.commandLine(of: page) == nil)
    }

    @Test func windowsAreWholeEachTime() {
        var state = ScriptWindows()
        state.windowsChanged([window("hp", WindowKind.label)], labels: [LabelInfo(name: "hp", text: "100")], textBoxes: [])
        #expect(state.labels["hp"]?.text == "100")
        state.windowsChanged([], labels: [], textBoxes: [])
        #expect(state.labels.isEmpty, "what a window gone showed goes with it")
    }

    @Test func aBackgroundIsARGBWithItsAlpha() {
        var label = window("hp", WindowKind.label)
        #expect(label.backgroundArgb == nil)
        label.background = ColorRun.rgb(0x102030)
        label.backgroundAlpha = 128
        #expect(label.backgroundArgb == 0x8010_2030)
    }
}
