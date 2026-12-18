import Testing
@testable import MudletCore

struct PackageUiTests {
    /// A shown window in the main window's area, unless told
    private func window(
        _ name: String, _ kind: String = "miniConsole", x: Int = 0, y: Int = 0, w: Int = 100, h: Int = 100,
        parent: String = "", parentKind: String = ""
    ) -> ScriptWindowInfo {
        ScriptWindowInfo(
            name: name, kind: kind, parent: parent, parentKind: parentKind, geometry: Rect(x: x, y: y, width: w, height: h),
            visible: true, shown: true
        )
    }

    private func area(_ textX: Int = 0, _ textY: Int = 0, _ textW: Int = 800, _ textH: Int = 600, _ looks: [MainArea.Look] = []) -> MainArea {
        MainArea(
            size: Size(width: 800, height: 600), grid: Size(width: 80, height: 30),
            textRect: Rect(x: textX, y: textY, width: textW, height: textH), looks: looks
        )
    }

    private func border(_ look: String, _ packages: String..., mobile: Bool = false) -> MainArea.Look {
        MainArea.Look(look: look, packages: packages, mobile: mobile)
    }

    private func names(_ drawn: (windows: [ScriptWindowInfo], mainArea: MainArea?)) -> [String] {
        drawn.windows.map(\.name)
    }

    private func drawn(_ windows: [ScriptWindowInfo], _ mainArea: MainArea? = nil, _ shownAnyway: Set<String> = [], largeWindow: Bool = false)
        -> (windows: [ScriptWindowInfo], mainArea: MainArea?)
    {
        PackageUi.drawn(windows, mainArea: mainArea, shownAnyway: shownAnyway, largeWindow: largeWindow)
    }

    @Test func anUndeclaredPackagesWindowsAreLeftOutAndTheRestDrawn() {
        var odd = window("odd", "label")
        // No package made it, so none could show it
        odd.mobile = false
        let windows = [
            window("hp", "label").by("GUI"),
            window("chat").by("Chat", mobile: true),
            window("mine", "label"),
            window("map", "mapper"),
            odd,
        ]
        #expect(names(drawn(windows)) == ["chat", "mine", "map", "odd"])
    }

    @Test func nothingLeftOutIsTheSameState() {
        let windows = [window("chat").by("Chat", mobile: true), window("mine")]
        let state = drawn(windows, area())
        #expect(state.windows == windows)
        #expect(state.mainArea == area())
    }

    @Test func thePlayerShowsAPackageAnyway() {
        let windows = [window("hp", "label").by("GUI"), window("both", "label").by("GUI", "Lib")]
        #expect(names(drawn(windows, nil, ["GUI"])) == ["hp", "both"])
        // One of the packages that made it is enough
        #expect(names(drawn(windows, nil, ["Lib"])) == ["both"])
    }

    @Test func whatAWindowLeftOutHoldsGoesWithIt() {
        let windows = [
            window("frame", "userWindow").by("GUI"),
            window("inner", "label", parent: "frame", parentKind: "userWindow").by("GUI"),
            // The profile's own, put in the package's window
            window("mine", "label", parent: "inner", parentKind: "label"),
            window("frame", "commandLine", parent: "frame", parentKind: "userWindow").by("GUI"),
            window("other", "label"),
        ]
        #expect(names(drawn(windows)) == ["other"])
    }

    @Test func aMapperOrAWindowDrawnForItsOwnPackageKeepsWhatHoldsIt() {
        let windows = [
            window("box", "scrollBox").by("GUI"),
            window("pane", "label", parent: "box", parentKind: "scrollBox").by("GUI"),
            window("map", "mapper", parent: "pane", parentKind: "label"),
            window("deco", "label", parent: "box", parentKind: "scrollBox").by("GUI"),
            window("holder", "userWindow").by("GUI"),
            window("gauge", "label", parent: "holder", parentKind: "userWindow").by("Gauges", mobile: true),
            window("shell", "userWindow").by("GUI"),
            // The profile's own keeps nothing: code compiled from a string is the profile's too
            window("mine", "label", parent: "shell", parentKind: "userWindow"),
        ]
        #expect(names(drawn(windows)) == ["box", "pane", "map", "holder", "gauge"])
    }

    @Test func theStarterUiStandsAsideForAnInterfaceThePlayerShowsAnyway() {
        let looks = [border("borderRight", PackageUi.starterUi, mobile: true), border("borderTop", "GUI")]
        let windows = [
            window("dock", "label", x: 600, y: 0, w: 200, h: 600).by(PackageUi.starterUi, mobile: true),
            window("section", "label", parent: "dock", parentKind: "label").by(PackageUi.starterUi, mobile: true),
            window("map", "mapper", parent: "section", parentKind: "label"),
            window("top", "label", x: 0, y: 0, w: 600, h: 40).by("GUI"),
            window("mine", "label"),
        ]
        let mainArea = area(0, 40, 600, 560, looks)
        let leftOut = drawn(windows, mainArea)
        #expect(names(leftOut) == ["dock", "section", "map", "mine"])
        #expect(leftOut.mainArea == area(0, 0, 600, 600, looks))
        // As on the desktop, where it stands aside for the game's interface and its map goes with it
        let shown = drawn(windows, mainArea, ["GUI"])
        #expect(names(shown) == ["top", "mine"])
        #expect(shown.mainArea == area(0, 40, 800, 560, looks))
        // A package shown anyway that draws nothing leaves it be
        let gone = drawn(windows, mainArea, ["Gone"])
        #expect(gone.windows == leftOut.windows && gone.mainArea == leftOut.mainArea)
    }

    @Test func onALargeWindowEveryPackagesInterfaceIsDrawnAndTheStarterUiStandsAsideForIt() {
        let looks = [border("borderRight", PackageUi.starterUi, mobile: true), border("borderTop", "GUI")]
        let windows = [
            window("dock", "label", x: 600, y: 0, w: 200, h: 600).by(PackageUi.starterUi, mobile: true),
            window("top", "label", x: 0, y: 0, w: 600, h: 40).by("GUI"),
            window("chat", "label").by("Chat", mobile: true),
            window("mine", "label"),
        ]
        let mainArea = area(0, 40, 600, 560, looks)
        let large = drawn(windows, mainArea, largeWindow: true)
        #expect(names(large) == ["top", "chat", "mine"])
        #expect(large.mainArea == area(0, 40, 800, 560, looks))
        // What the player chose for a smaller window changes nothing on a large one
        let chosen = drawn(windows, mainArea, ["GUI"], largeWindow: true)
        #expect(chosen.windows == large.windows && chosen.mainArea == large.mainArea)
        #expect(names(drawn(windows, mainArea, largeWindow: false)) == ["dock", "chat", "mine"])
    }

    @Test func aLargeWindowWithOnlyDeclaredInterfacesKeepsTheStarterUi() {
        let windows = [window("dock", "label").by(PackageUi.starterUi, mobile: true), window("chat").by("Chat", mobile: true)]
        #expect(drawn(windows, largeWindow: true).windows == windows)
    }

    @Test func aMainWindowIsCompactAsMudletReadsItsSizeClassesInDp() {
        #expect(!PackageUi.compactMainWindow(Size(width: 600, height: 480), pixelScale: 1.0))
        #expect(PackageUi.compactMainWindow(Size(width: 599, height: 900), pixelScale: 1.0))
        #expect(PackageUi.compactMainWindow(Size(width: 1200, height: 479), pixelScale: 1.0))
        // Mudlet's pixels over its pixels per dp
        #expect(!PackageUi.compactMainWindow(Size(width: 1200, height: 960), pixelScale: 2.0))
        #expect(PackageUi.compactMainWindow(Size(width: 1199, height: 960), pixelScale: 2.0))
        #expect(PackageUi.compactMainWindow(Size(width: 600, height: 480), pixelScale: 1.25))
    }

    @Test func theUndeclaredUiNamesThePackagesOfWhatIsLeftOut() {
        let windows = [window("hp", "label").by("GUI", "Lib"), window("chat").by("Chat", mobile: true), window("mine")]
        let mainArea = area(0, 40, 800, 560, [border("borderTop", "Frame"), border("appStyleSheet", "Theme", mobile: true)])
        #expect(PackageUi.undeclaredUi(windows, mainArea: mainArea) == ["GUI", "Lib", "Frame"])
        #expect(PackageUi.undeclaredUi([], mainArea: nil) == [])
    }

    @Test func aBorderLeftOutGivesItsStripToTheConsole() {
        let looks = [border("borderTop", "GUI"), border("borderBottom", "GUI"), border("borderLeft", "GUI"), border("borderRight", "GUI")]
        let mainArea = area(100, 40, 600, 500, looks)
        #expect(drawn([], mainArea).mainArea == area(0, 0, 800, 600, looks))
        #expect(drawn([], mainArea, ["GUI"]).mainArea == mainArea)
    }

    @Test func aDeclaredBorderOrOneThePlayerShowsStays() {
        let looks = [border("borderTop", "GUI", mobile: true), border("borderLeft", "Frame"), border("borderRight", "Lib")]
        #expect(drawn([], area(100, 40, 600, 560, looks), ["Lib"]).mainArea == area(0, 40, 700, 560, looks))
    }

    @Test func aBorderLeftOutStopsAtAWindowDrawnInIt() {
        let looks = [border("borderTop", "GUI"), border("borderRight", "GUI")]
        let windows = [
            window("gauges", "label", x: 0, y: 0, w: 300, h: 25).by("Gauges", mobile: true),
            window("frame", "label", x: 0, y: 25, w: 800, h: 15).by("GUI"),
            window("side", "mapper", x: 750, y: 100, w: 50, h: 50),
        ]
        let state = drawn(windows, area(0, 40, 700, 560, looks))
        #expect(names(state) == ["gauges", "side"])
        #expect(state.mainArea == area(0, 25, 750, 575, looks))
    }
}

private extension ScriptWindowInfo {
    func by(_ packages: String..., mobile: Bool = false) -> ScriptWindowInfo {
        var window = self
        window.packages = packages
        window.mobile = mobile
        return window
    }
}
