import Testing

@testable import MudletCore

// Where the console and the script windows are drawn: Android's WindowLayoutTest
@Suite struct WindowLayoutTests {
    private static let header = 100.0
    // Mudlet's characters 8 px wide (the estimate of (7.9, 8.1]) and the app's 16: 2 points per Mudlet pixel
    private let font = CharWidth(7.9, 8.1)

    private func w(
        _ name: String, _ kind: String = WindowKind.miniConsole, x: Int = 0, y: Int = 0, w: Int = 100, h: Int = 100,
        parent: String = "", parentKind: String = "", shown: Bool = true, stack: Int = 0, inDock: Bool = false,
        dock: ScriptWindowInfo.Dock? = nil
    ) -> ScriptWindowInfo {
        ScriptWindowInfo(
            name: name, kind: kind, parent: parent, parentKind: parentKind, geometry: Rect(x: x, y: y, width: w, height: h),
            visible: shown, shown: shown, stackOrder: stack, inDock: inDock || dock != nil, dock: dock)
    }

    private func main(_ w: Int, _ h: Int, _ columns: Int, _ rows: Int, _ x: Int, _ y: Int, _ tw: Int, _ th: Int) -> MainArea {
        MainArea(size: Size(width: w, height: h), grid: Size(width: columns, height: rows), textRect: Rect(x: x, y: y, width: tw, height: th))
    }

    private func state(_ area: MainArea?, _ windows: ScriptWindowInfo...) -> ScriptWindows {
        ScriptWindows(windows: windows, mainArea: area, charWidth: font)
    }

    private func area(_ w: Double, _ h: Double, fitted: Bool, selectedPage: WindowKey? = nil) -> WindowLayout.Area {
        WindowLayout.Area(w: w, h: h, fitted: fitted, appCharWidth: 16, headerHeight: Self.header, selectedPage: selectedPage)
    }

    private func dock(_ side: String, floating: Bool = false) -> ScriptWindowInfo.Dock {
        ScriptWindowInfo.Dock(autoDock: true, area: side, floating: floating, title: side)
    }

    @Test func autoIsFittedFrom600Points() {
        #expect(WindowLayout.fitted(.auto, width: 600))
        #expect(!WindowLayout.fitted(.auto, width: 599))
        #expect(WindowLayout.fitted(.fitted, width: 300))
        #expect(!WindowLayout.fitted(.stacked, width: 900))
        #expect(WindowLayout.fitted(.auto, width: 360, adaptive: true), "an adaptive profile at any width")
        #expect(!WindowLayout.fitted(.stacked, width: 360, adaptive: true), "but the player's choice stands")
    }

    @Test func scriptsReadTheLandscapeWindowStackedAndTheUprightOneOfAnAdaptiveProfile() {
        // An upright phone's game area, 800 by 1600 points; Mudlet's pixels are 2 points each
        func read(_ adaptive: Bool) -> (Double, Double) {
            let layout = WindowLayout.of(state(nil), area(800, 1600, fitted: WindowLayout.fitted(.auto, width: 400, adaptive: adaptive)))
            let size = layout.mainWindowSize!
            let device = layout.device(density: 3, pointer: false)!
            #expect(device == MainWindowDevice(coarsePointer: true, hover: false, devicePixelRatio: 3, pixelScale: 0.5))
            // What getMainWindowInfo() gives: getMainWindowSize() over pixelScale, in points
            return (Double(size.width) / device.pixelScale, Double(size.height) / device.pixelScale)
        }
        #expect(read(false) == (1600, 800))
        #expect(read(true) == (800, 1600))
    }

    @Test func noDeviceIsGivenWhileMudletsFontIsUnknown() {
        #expect(WindowLayout.of(ScriptWindows(), area(800, 1600, fitted: false)).device(density: 2, pointer: false) == nil)
    }

    @Test func fittedDrawsTheMainAreaScaledWithTheConsoleInItsTextRectangle() {
        let layout = WindowLayout.of(state(main(800, 500, 75, 25, 100, 50, 600, 400), w("chat", w: 240, h: 200)), area(1600, 1000, fitted: true))
        #expect(layout.scale == 2)
        #expect(layout.mainWindowSize == Size(width: 800, height: 500))
        #expect(layout.console == LayoutRect(200, 100, 1200, 800))
        #expect(layout.main == LayoutRect(0, 0, 1600, 1000))
        #expect(layout.windows.map(\.rect) == [LayoutRect(0, 0, 480, 400)])
        #expect(layout.pages.isEmpty)
    }

    @Test func aConsoleOverAllOfTheMainConsolesTextCoversItButALabelOrASmallerOneDoesNot() {
        let area = main(400, 800, 50, 40, 0, 48, 400, 704)
        func covered(_ windows: ScriptWindowInfo...) -> Bool {
            WindowLayout.of(ScriptWindows(windows: windows, mainArea: area, charWidth: font), self.area(800, 1600, fitted: true)).consoleCovered
        }
        #expect(covered(w("chat", y: 48, w: 400, h: 704)))
        #expect(covered(w("chat", w: 400, h: 800)))
        #expect(!covered(w("chat", y: 48, w: 400, h: 704, shown: false)))
        #expect(!covered(w("chat", y: 48, w: 400, h: 700)))
        #expect(!covered(w("overlay", WindowKind.label, y: 48, w: 400, h: 704)))
        #expect(!covered())
    }

    @Test func fittedDocksTakeAQuarterEachUpToHalfAndTheRestArePages() {
        let layout = WindowLayout.of(
            state(
                nil,
                w("left", WindowKind.userWindow, w: 200, h: 450, dock: dock("left")),
                w("right", WindowKind.userWindow, dock: dock("right")),
                w("more", WindowKind.userWindow, dock: dock("right")),
                w("floating", WindowKind.userWindow, dock: dock("right", floating: true)),
                w("inLeft", w: 50, h: 50, parent: "left", parentKind: WindowKind.userWindow)),
            area(1600, 1000, fitted: true))
        #expect(layout.dockHeaders.map(\.window.name) == ["left", "right"])
        #expect(layout.dockHeaders[0].rect == LayoutRect(0, 0, 400, Self.header))
        func rect(_ name: String) -> LayoutRect? { layout.windows.first { $0.window.name == name }?.rect }
        #expect(rect("left") == LayoutRect(0, Self.header, 400, 1000 - Self.header))
        #expect(rect("right") == LayoutRect(1200, Self.header, 400, 1000 - Self.header))
        #expect(rect("inLeft") == LayoutRect(0, Self.header, 100, 100), "in the dock's pixels, 2 points to each")
        #expect(layout.pages.map(\.name) == ["more", "floating"])
        #expect(layout.console == LayoutRect(400, 0, 800, 1000))
        #expect(layout.main == LayoutRect(400, 0, 800, 1000))
        #expect(layout.mainWindowSize == Size(width: 400, height: 500))
        #expect(layout.placements["left"] == Placement(0, 50, 200, 450, floating: false))
        #expect(layout.placements["right"] == Placement(600, 50, 200, 450, floating: false))
        #expect(layout.placements["more"] == Placement(200, 50, 400, 450, floating: false), "pages fill the pane")
        #expect(layout.placements["floating"] == Placement(200, 50, 400, 450, floating: true))
    }

    @Test func stackedPutsTheBordersAboveAndBelowTheWindowsOverTheTextOverItAndTheSidesInPages() {
        let layout = WindowLayout.of(
            state(
                main(1000, 500, 100, 25, 100, 50, 800, 400),
                w("title", w: 1000, h: 50),
                w("status", y: 450, w: 500, h: 50),
                w("map", y: 50, w: 100, h: 400),
                w("gauge", WindowKind.label, x: 900, y: 50, w: 100, h: 400),
                w("chat", x: 500, y: 50, w: 400, h: 100),
                w("log", x: 100, y: 350, w: 200, h: 100),
                w("side", WindowKind.userWindow, dock: dock("right"))),
            area(800, 1600, fitted: false, selectedPage: WindowKey("map", WindowKind.miniConsole)))
        func rect(_ name: String) -> LayoutRect? { layout.windows.first { $0.window.name == name }?.rect }
        #expect(layout.mainWindowSize == Size(width: 800, height: 400), "Mudlet gets the area as it would be in landscape")
        #expect(layout.console == LayoutRect(0, 40, 800, 1520))
        #expect(layout.main == LayoutRect(0, 0, 800, 1600))
        #expect(rect("title") == LayoutRect(0, 0, 800, 40))
        #expect(rect("status") == LayoutRect(0, 1560, 400, 40))
        #expect(rect("chat") == LayoutRect(400, 40, 400, 100))
        #expect(rect("log") == LayoutRect(0, 1460, 200, 100))
        #expect(layout.pages.map(\.name) == ["map", "side"], "a label in a side border is no page")
        #expect(!layout.windows.contains { ["map", "gauge", "side"].contains($0.window.name) })
        #expect(layout.pane == LayoutRect(0, 40, 800, 1520))
        #expect(layout.paneWindows.map(\.rect) == [LayoutRect(0, 140, 800, 1420)])
        #expect(layout.placements["side"] == Placement(0, 70, 400, 710, floating: false))
    }

    @Test func stackedBordersTakeAtMostHalfTheHeight() {
        let layout = WindowLayout.of(state(main(1000, 500, 75, 12, 0, 200, 1000, 100)), area(800, 400, fitted: false))
        #expect(layout.console == LayoutRect(0, 100, 800, 200))
    }

    @Test func withoutMudletsFontNothingIsSentButTheWindowsAreDrawn() {
        let layout = WindowLayout.of(
            ScriptWindows(
                windows: [w("chat", w: 400, h: 250), w("side", WindowKind.userWindow, dock: dock("left"))],
                mainArea: main(800, 500, 40, 10, 0, 0, 800, 500)),
            area(1600, 1000, fitted: true))
        #expect(layout.scale == nil)
        #expect(layout.mainWindowSize == nil)
        #expect(layout.placements.isEmpty)
        #expect(layout.windows.first { $0.window.name == "chat" }?.rect == LayoutRect(400, 0, 600, 500))
    }

    @Test func windowsAreCutToTheirAreaAndToTheirParentsAndHiddenOnesLeftOut() {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                w("box", WindowKind.userWindow, x: 700, w: 200, h: 100),
                w("inside", w: 200, h: 50, parent: "box", parentKind: WindowKind.userWindow),
                w("hidden", w: 10, h: 10, shown: false)),
            area(1600, 1000, fitted: true))
        #expect(layout.windows.first { $0.window.name == "box" }?.rect == LayoutRect(1400, 0, 200, 200))
        let inside = layout.windows.first { $0.window.name == "inside" }
        #expect(inside?.rect == LayoutRect(1400, 0, 200, 100))
        #expect(inside?.full == LayoutRect(1400, 0, 400, 100))
        #expect(!layout.windows.contains { $0.window.name == "hidden" })
    }

    private func inBox(_ name: String, _ kind: String = WindowKind.miniConsole, x: Int = 0, y: Int = 0, w width: Int = 100, h: Int = 100, shown: Bool = true) -> ScriptWindowInfo {
        w(name, kind, x: x, y: y, w: width, h: h, parent: "box", parentKind: WindowKind.scrollBox, shown: shown)
    }

    @Test func aScrollBoxsWindowsPastItsEdgeArePlacedInItsContentToScrollTo() {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                w("box", WindowKind.scrollBox, x: 100, y: 50, w: 200, h: 100),
                inBox("top", w: 200, h: 50),
                inBox("below", y: 150, w: 200, h: 50),
                inBox("beside", WindowKind.label, x: 250, w: 50, h: 50),
                w("over", x: 100, y: 50, w: 10, h: 10, stack: 1)),
            area(1600, 1000, fitted: true))
        let box = layout.windows.first { $0.window.name == "box" }
        #expect(box?.rect == LayoutRect(200, 100, 400, 200))
        #expect(box?.content == LayoutRect(200, 100, 600, 400))
        let below = layout.windows.first { $0.window.name == "below" }
        #expect(below?.rect == LayoutRect(200, 400, 400, 100), "placed as the box at its top left shows them, not cut")
        #expect(layout.windows.map { "\($0.window.name):\($0.scrollBox?.name ?? "-")" } == ["box:-", "top:box", "below:box", "beside:box", "over:-"])

        let drawn = DrawnWindow.of(layout.windows)
        #expect(drawn.map(\.placed.window.name) == ["box", "over"])
        #expect(drawn[0].scrolled.map(\.placed.rect) == [LayoutRect(0, 0, 400, 100), LayoutRect(0, 300, 400, 100), LayoutRect(500, 0, 100, 100)], "from the content's top left")
    }

    @Test func aScrollBoxsContentIsSizedAsQtSizesItsWidget() {
        func content(_ inside: ScriptWindowInfo...) -> LayoutRect? {
            let box = w("box", WindowKind.scrollBox, w: 200, h: 100)
            let layout = WindowLayout.of(
                ScriptWindows(windows: [box] + inside, mainArea: main(800, 500, 100, 25, 0, 0, 800, 500), charWidth: font),
                area(1600, 1000, fitted: true))
            return layout.windows.first { $0.window.name == "box" }?.content
        }
        #expect(content(inBox("a", x: 10, y: 10, w: 100, h: 100)) == LayoutRect(0, 0, 240, 240))
        #expect(content(inBox("a", x: 20, w: 100, h: 50), inBox("hidden", h: 400, shown: false), inBox("none", w: 0, h: 0)) == LayoutRect(0, 0, 280, 100))
        #expect(content(inBox("left", x: -50, w: 100, h: 50), inBox("wide", w: 300, h: 50)) == LayoutRect(0, 0, 500, 100))
        #expect(content() == LayoutRect(0, 0, 400, 200), "with nothing shown in it, it does not scroll")
    }

    @Test func parentsComeBeforeTheirChildrenAndSiblingsByStackWithoutConsolesOwnCommandLines() {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                w("high", stack: 1),
                w("low", stack: 0),
                w("high", WindowKind.commandLine, w: 0, h: 0, parent: "high", parentKind: WindowKind.miniConsole),
                w("inLow", WindowKind.label, w: 10, h: 10, parent: "low", parentKind: WindowKind.miniConsole)),
            area(1600, 1000, fitted: true))
        #expect(layout.windows.map(\.window.name) == ["low", "inLow", "high"])
    }

    @Test func aMapInTheMainAreaIsPlacedAsAnyWindowAndADockedOneIsAPage() {
        let area = main(800, 500, 100, 25, 0, 0, 600, 500)
        let fitted = WindowLayout.of(state(area, w("mapper", WindowKind.mapper, x: 600, w: 200, h: 250)), self.area(1600, 1000, fitted: true))
        #expect(fitted.windows.map(\.rect) == [LayoutRect(1200, 0, 400, 500)])
        #expect(fitted.pages.isEmpty)
        let docked = w("mapper", WindowKind.mapper, w: 800, h: 500, inDock: true)
        for isFitted in [true, false] {
            let layout = WindowLayout.of(state(area, docked), self.area(1600, 1000, fitted: isFitted, selectedPage: docked.key))
            #expect(layout.windows.isEmpty)
            #expect(layout.pages == [docked])
            #expect(layout.paneWindows.map(\.window) == [docked])
            #expect(layout.mapperDrawn)
            #expect(!WindowLayout.of(state(area, docked), self.area(1600, 1000, fitted: isFitted)).mapperDrawn, "a page no one opened")
        }
    }

    // A titled MXP frame at y in the main area, its pages "tabs" (its own console), "chat" and "log", with the one at
    // current in front
    private func frameWithTabs(current: Int, y: Int = 30) -> [ScriptWindowInfo] {
        let names = ["tabs", "chat", "log"]
        let tabs = ScriptWindowInfo.FrameTabs(pages: names, titles: names.map(\.capitalized), current: current)
        return names.enumerated().map { i, name in
            var frame = w(name, WindowKind.mxpFrame, y: y, w: 200, h: 270, shown: i == current)
            if i == 0 { frame.frameTabs = tabs }
            return frame
        }
    }

    @Test func anMXPFramesTabsGoAboveThePageInFrontAtLeastAHeaderTallAndInsideTheArea() {
        let area = main(800, 500, 100, 25, 200, 0, 600, 500)
        let low = WindowLayout.of(ScriptWindows(windows: frameWithTabs(current: 1, y: 230), mainArea: area, charWidth: font), self.area(1600, 1000, fitted: true))
        #expect(low.windows.map(\.window.name) == ["chat"], "only the page in front")
        #expect(low.windows.first?.rect == LayoutRect(0, 460, 400, 540))
        #expect(low.frameTabs.map(\.frame.name) == ["tabs"])
        #expect(low.frameTabs.first?.rect == LayoutRect(0, 360, 400, Self.header), "Mudlet's 30 pixels are 60, less than a header")
        let scaled = WindowLayout.of(
            ScriptWindows(windows: frameWithTabs(current: 1, y: 230), mainArea: area, charWidth: font),
            WindowLayout.Area(w: 1600, h: 1000, fitted: true, appCharWidth: 16, headerHeight: 40))
        #expect(scaled.frameTabs.first?.rect == LayoutRect(0, 400, 400, 60))
        let high = WindowLayout.of(ScriptWindows(windows: frameWithTabs(current: 0), mainArea: area, charWidth: font), self.area(1600, 1000, fitted: true))
        #expect(high.frameTabs.first?.rect == LayoutRect(0, 0, 400, Self.header), "inside the area, over the page's top")
    }

    @Test func inAPageAnMXPFramesTabsGoAboveThePageInFrontToo() {
        let frames = frameWithTabs(current: 1, y: 230).map { frame in
            var frame = frame
            frame.parent = "ui"
            frame.parentKind = WindowKind.userWindow
            return frame
        }
        let ui = w("ui", WindowKind.userWindow, w: 400, h: 600, dock: dock("right"))
        let layout = WindowLayout.of(
            ScriptWindows(windows: [ui] + frames, mainArea: main(800, 500, 100, 25, 0, 0, 800, 500), charWidth: font),
            area(800, 1600, fitted: false, selectedPage: ui.key))
        let chat = layout.paneWindows.first { $0.window.name == "chat" }
        let strip = layout.paneFrameTabs.first { $0.frame.name == "tabs" }
        #expect(chat != nil && strip != nil)
        if let chat, let strip { #expect(strip.rect.y + strip.rect.h == chat.full.y, "above it, not over its top") }
    }

    @Test func stackedGivesMudletALandscapeWindowWhateverTheAreasShape() {
        let landscape = WindowLayout.of(state(main(1000, 500, 100, 25, 0, 0, 1000, 500)), area(1600, 800, fitted: false))
        #expect(landscape.mainWindowSize == Size(width: 800, height: 400))
    }

    @Test func thePanesHeaderIsAHeaderTallAboveAFramesTabsAndWithNoWindowBelowIt() {
        let area = main(1000, 500, 100, 25, 300, 50, 600, 400)
        let chat = WindowKey("chat", WindowKind.mxpFrame)
        let tabs = WindowLayout.of(
            ScriptWindows(windows: frameWithTabs(current: 1, y: 80), mainArea: area, charWidth: font),
            self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(tabs.paneHeader == LayoutRect(0, 40, 800, Self.header), "above the tabs, not down to the page under them")
        let floating = w("chat", WindowKind.userWindow, dock: dock("right", floating: true))
        let low = WindowLayout.of(state(nil, floating), self.area(800, 60, fitted: true, selectedPage: floating.key))
        #expect(low.paneWindows.isEmpty, "no room below the header")
        #expect(low.paneHeader == LayoutRect(0, 0, 800, 60))
        #expect(low.openPage?.key == floating.key, "its header still names it")
        #expect(tabs.openPage?.name == "chat")
        #expect(WindowLayout.of(state(nil, floating), self.area(800, 600, fitted: true)).paneHeader == nil)
    }

    @Test func stackedAPageInFrontOpensBelowItsTabsAndTheOneBroughtForwardStaysOpen() {
        let area = main(1000, 500, 100, 25, 300, 50, 600, 400)
        let chat = WindowKey("chat", WindowKind.mxpFrame)
        let layout = WindowLayout.of(
            ScriptWindows(windows: frameWithTabs(current: 1, y: 80), mainArea: area, charWidth: font),
            self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(layout.pages.map(\.name) == ["chat"])
        #expect(layout.selectedPage == chat)
        #expect(layout.paneFrameTabs.first?.rect == LayoutRect(0, 140, 800, Self.header))
        #expect(layout.paneWindows.map(\.rect) == [LayoutRect(0, 240, 800, 1320)])
        let forward = WindowLayout.of(
            ScriptWindows(windows: frameWithTabs(current: 2, y: 80), mainArea: area, charWidth: font),
            self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(forward.selectedPage == WindowKey("log", WindowKind.mxpFrame), "the one brought forward stays open")
        let gone = WindowLayout.of(state(area), self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(gone.selectedPage == nil)
        #expect(gone.pane == nil)
    }

    @Test func charWidthNarrowsWithEachGridAndStartsAgainWhenTheFontChanges() {
        var windows = ScriptWindows()
        windows.mainAreaChanged(main(800, 500, 100, 25, 0, 0, 800, 500))
        #expect(windows.charWidth == CharWidth(800.0 / 101, 8))
        windows.mainAreaChanged(main(810, 500, 101, 25, 0, 0, 810, 500))
        #expect(windows.charWidth == CharWidth(810.0 / 102, 8))
        windows.mainAreaChanged(main(800, 500, 40, 25, 0, 0, 800, 500))
        #expect(windows.charWidth == CharWidth(810.0 / 102, 8), "a grid at Mudlet's floor says nothing")
        windows.mainAreaChanged(main(800, 500, 50, 25, 0, 0, 800, 500))
        #expect(windows.charWidth == CharWidth(800.0 / 51, 16), "one that does not fit is a new font")
    }
}
