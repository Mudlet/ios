import Testing
@testable import MudletCore

/// Where the game screen draws the main console and the script windows, fitted and stacked
struct WindowLayoutTests {
    private static let header = 100.0

    // Mudlet's characters 8 px wide (the estimate of (7.9, 8.1]) and the app's 16: 2 screen pixels per Mudlet pixel
    private let font = CharWidth(7.9, 8.1)

    private func state(_ area: MainArea?, _ windows: ScriptWindowInfo...) -> ScriptWindows {
        var state = ScriptWindows().afterWindows(windows, labels: [], textBoxes: [])
        if let area { state = state.afterMainArea(area) }
        state.charWidth = font
        return state
    }

    private func area(_ w: Double, _ h: Double, fitted: Bool, selectedPage: WindowKey? = nil) -> WindowLayout.Area {
        WindowLayout.Area(w: w, h: h, fitted: fitted, appCharWidth: 16, headerHeight: Self.header, selectedPage: selectedPage)
    }

    // mainArea's fields in Android's order: the size, the grid and the text's rectangle
    private func main(_ w: Int, _ h: Int, _ columns: Int, _ rows: Int, _ textX: Int, _ textY: Int, _ textW: Int, _ textH: Int) -> MainArea {
        mudletArea(w, h, columns: columns, rows: rows, textX: textX, textY: textY, textW: textW, textH: textH)
    }

    private func dock(_ area: String, floating: Bool = false, title: String = "") -> ScriptWindowInfo.Dock {
        ScriptWindowInfo.Dock(autoDock: true, area: area, floating: floating, title: title)
    }

    private func inBox(
        _ name: String,
        _ kind: String = WindowKind.miniConsole,
        x: Int = 0,
        y: Int = 0,
        w: Int = 100,
        h: Int = 100,
        shown: Bool = true,
        box: String = "box"
    ) -> ScriptWindowInfo {
        scriptWindow(name, kind, x: x, y: y, w: w, h: h, parent: box, parentKind: WindowKind.scrollBox, shown: shown)
    }

    private func rectOf(_ name: String, _ layout: WindowLayout) -> PxRect? {
        layout.windows.first { $0.window.name == name }?.rect
    }

    @Test func autoIsFittedFrom600Points() {
        #expect(WindowLayout.fitted(.auto, width: 600))
        #expect(!WindowLayout.fitted(.auto, width: 599))
        #expect(WindowLayout.fitted(.fitted, width: 300))
        #expect(!WindowLayout.fitted(.stacked, width: 900))
    }

    @Test func autoDrawsAnAdaptiveProfileFittedAtAnyWidthButThePlayersChoiceStands() {
        #expect(WindowLayout.fitted(.auto, width: 360, adaptive: true))
        #expect(!WindowLayout.fitted(.auto, width: 360, adaptive: false))
        #expect(!WindowLayout.fitted(.stacked, width: 360, adaptive: true))
        #expect(WindowLayout.fitted(.fitted, width: 360, adaptive: false))
    }

    @Test func scriptsReadTheLandscapeWindowStackedAndTheUprightOneOfAnAdaptiveProfile() throws {
        // An upright phone's game area, 400 by 800 points at 2 pixels per point; Mudlet's pixels are 2 screen pixels each
        func read(_ adaptive: Bool) throws -> [Double] {
            let layout = WindowLayout.of(state(nil), area(800, 1600, fitted: WindowLayout.fitted(.auto, width: 400, adaptive: adaptive)))
            let size = try #require(layout.mainWindowSize)
            let device = try #require(layout.device(density: 2, mouse: false))
            #expect(device == MainWindowDevice(coarsePointer: true, hover: false, devicePixelRatio: 2, pixelScale: 1))
            // What getMainWindowInfo() gives: getMainWindowSize() over pixelScale
            return [Double(size.width) / device.pixelScale, Double(size.height) / device.pixelScale]
        }
        #expect(try read(false) == [800, 400])
        #expect(try read(true) == [400, 800])
    }

    @Test func theDeviceGivesMudletsPixelsPerPointSoScriptsReadTheMainWindowInPoints() throws {
        // Fitted, what the docks leave of the area: 800 by 1000 pixels of the 1600 by 1000, at 3 pixels per point
        let side = scriptWindow("side", WindowKind.userWindow, dock: dock("left", title: "Side"))
        let right = scriptWindow("right", WindowKind.userWindow, dock: dock("right", title: "Right"))
        let fitted = WindowLayout.of(state(nil, side, right), area(1600, 1000, fitted: true))
        #expect(fitted.main == PxRect(400, 0, 800, 1000))
        let device = try #require(fitted.device(density: 3, mouse: true))
        #expect(device == MainWindowDevice(coarsePointer: false, hover: true, devicePixelRatio: 3, pixelScale: 1.5))
        #expect(fitted.mainWindowSize == Size(width: 400, height: 500))
        #expect(abs(800.0 / 3 - 400 / device.pixelScale) < 0.01)
        #expect(abs(1000.0 / 3 - 500 / device.pixelScale) < 0.01)
    }

    @Test func noDeviceIsGivenWhileMudletsFontIsUnknown() {
        let layout = WindowLayout.of(ScriptWindows(), area(800, 1600, fitted: false))
        #expect(layout.device(density: 2, mouse: false) == nil)
    }

    @Test func fittedDrawsTheMainAreaScaledWithTheConsoleInItsTextRectangle() throws {
        let layout = WindowLayout.of(
            state(main(800, 500, 75, 25, 100, 50, 600, 400), scriptWindow("chat", x: 0, y: 0, w: 240, h: 200)),
            area(1600, 1000, fitted: true)
        )
        #expect(abs(try #require(layout.scale) - 2) < 1e-9)
        #expect(layout.mainWindowSize == Size(width: 800, height: 500))
        #expect(layout.console == PxRect(200, 100, 1200, 800))
        // The console and its borders, which setBorderColor() colours
        #expect(layout.main == PxRect(0, 0, 1600, 1000))
        #expect(rectOf("chat", layout) == PxRect(0, 0, 480, 400))
        #expect(layout.pages.isEmpty)
    }

    @Test func aConsoleOverAllOfTheMainConsolesTextCoversItButALabelOrASmallerOneDoesNot() {
        // The starter UI in a compact main window: a chat tab open over the text, between the vitals and the buttons
        let area = main(400, 800, 50, 40, 0, 48, 400, 704)
        func covered(_ windows: ScriptWindowInfo...) -> Bool {
            var state = ScriptWindows().afterWindows(windows, labels: [], textBoxes: []).afterMainArea(area)
            state.charWidth = font
            return WindowLayout.of(state, self.area(800, 1600, fitted: true)).consoleCovered
        }
        #expect(covered(scriptWindow("chat", x: 0, y: 48, w: 400, h: 704)))
        #expect(covered(scriptWindow("chat", x: 0, y: 0, w: 400, h: 800)))
        #expect(!covered(scriptWindow("chat", x: 0, y: 48, w: 400, h: 704, shown: false)))
        #expect(!covered(scriptWindow("chat", x: 0, y: 48, w: 400, h: 700)))
        #expect(!covered(scriptWindow("overlay", WindowKind.label, x: 0, y: 48, w: 400, h: 704)))
        #expect(!covered())
    }

    @Test func fittedDocksTakeAQuarterEachUpToHalfAndTheRestArePages() {
        let more = scriptWindow("more", WindowKind.userWindow, dock: dock("right", title: "More"))
        let floating = scriptWindow("floating", WindowKind.userWindow, dock: dock("right", floating: true, title: "Floating"))
        let inLeft = scriptWindow("inLeft", x: 0, y: 0, w: 50, h: 50, parent: "left", parentKind: WindowKind.userWindow)
        // The left dock as the engine has it after the placement below: 200 by 450
        let layout = WindowLayout.of(
            state(
                nil,
                scriptWindow("left", WindowKind.userWindow, w: 200, h: 450, dock: dock("left", title: "Left")),
                scriptWindow("right", WindowKind.userWindow, dock: dock("right", title: "Right")),
                more, floating, inLeft
            ),
            area(1600, 1000, fitted: true)
        )

        #expect(layout.dockHeaders.map(\.window.name) == ["left", "right"])
        #expect(layout.dockHeaders[0].rect == PxRect(0, 0, 400, Self.header))
        #expect(rectOf("left", layout) == PxRect(0, Self.header, 400, 1000 - Self.header))
        #expect(rectOf("right", layout) == PxRect(1200, Self.header, 400, 1000 - Self.header))
        // A window in a dock, in the dock's pixels: 2 screen pixels to each here
        #expect(rectOf("inLeft", layout) == PxRect(0, Self.header, 100, 100))
        #expect(layout.pages.map(\.name) == ["more", "floating"])
        // The main window has what is left, and without mainArea the console fills it
        #expect(layout.console == PxRect(400, 0, 800, 1000))
        #expect(layout.main == PxRect(400, 0, 800, 1000))
        #expect(layout.mainWindowSize == Size(width: 400, height: 500))
        #expect(layout.placements["left"] == Placement(geometry: Rect(x: 0, y: 50, width: 200, height: 450), floating: false))
        #expect(layout.placements["right"] == Placement(geometry: Rect(x: 600, y: 50, width: 200, height: 450), floating: false))
        // Pages fill the pane, over the main window's area, below its header
        #expect(layout.placements["more"] == Placement(geometry: Rect(x: 200, y: 50, width: 400, height: 450), floating: false))
        #expect(layout.placements["floating"] == Placement(geometry: Rect(x: 200, y: 50, width: 400, height: 450), floating: true))
    }

    @Test func stackedPutsTheBordersAboveAndBelowTheWindowsOverTheTextOverItAndTheSidesInPages() {
        // A 1000 by 500 main window with borders of 100 left and right and 50 top and bottom
        let layout = WindowLayout.of(
            state(
                main(1000, 500, 100, 25, 100, 50, 800, 400),
                scriptWindow("title", x: 0, y: 0, w: 1000, h: 50),
                scriptWindow("status", x: 0, y: 450, w: 500, h: 50),
                scriptWindow("map", x: 0, y: 50, w: 100, h: 400),
                scriptWindow("gauge", WindowKind.label, x: 900, y: 50, w: 100, h: 400),
                scriptWindow("chat", x: 500, y: 50, w: 400, h: 100),
                scriptWindow("log", x: 100, y: 350, w: 200, h: 100),
                scriptWindow("side", WindowKind.userWindow, dock: dock("right", title: "Side"))
            ),
            area(800, 1600, fitted: false, selectedPage: WindowKey("map", WindowKind.miniConsole))
        )
        // Mudlet gets the area as it would be in landscape
        #expect(layout.mainWindowSize == Size(width: 800, height: 400))
        // The borders at the width's scale, 0.8; the console fills the width between them
        #expect(layout.console == PxRect(0, 40, 800, 1520))
        // The console and the bands of its borders
        #expect(layout.main == PxRect(0, 0, 800, 1600))
        #expect(rectOf("title", layout) == PxRect(0, 0, 800, 40))
        #expect(rectOf("status", layout) == PxRect(0, 1560, 400, 40))
        // Over the text at the text's scale, 1 here, from the console's top or bottom, whichever is nearer
        #expect(rectOf("chat", layout) == PxRect(400, 40, 400, 100))
        #expect(rectOf("log", layout) == PxRect(0, 1460, 200, 100))
        // The left border's console and the dock are pages; a label in a side border is not one
        #expect(layout.pages.map(\.name) == ["map", "side"])
        #expect(!layout.windows.contains { ["map", "gauge", "side"].contains($0.window.name) })
        #expect(layout.pane == PxRect(0, 40, 800, 1520))
        #expect(layout.paneWindows == [PlacedWindow(window: layout.pages[0], rect: PxRect(0, 140, 800, 1420), full: PxRect(0, 140, 800, 1420))])
        #expect(layout.placements["side"] == Placement(geometry: Rect(x: 0, y: 70, width: 400, height: 710), floating: false))
    }

    @Test func stackedBordersTakeAtMostHalfTheHeight() {
        // Borders of 200 at the top and the bottom of a 1000 by 500 window, in an area 800 by 400: 0.8 would give them 320
        let layout = WindowLayout.of(state(main(1000, 500, 75, 12, 0, 200, 1000, 100)), area(800, 400, fitted: false))
        #expect(layout.console == PxRect(0, 100, 800, 200))
    }

    @Test func withoutMudletsFontNothingIsSentButTheWindowsAreDrawn() {
        let state = ScriptWindows()
            .afterWindows([scriptWindow("chat", w: 400, h: 250), scriptWindow("side", WindowKind.userWindow, dock: dock("left"))], labels: [], textBoxes: [])
            .afterMainArea(main(800, 500, 40, 10, 0, 0, 800, 500))
        let layout = WindowLayout.of(state, area(1600, 1000, fitted: true))
        #expect(layout.scale == nil)
        #expect(layout.mainWindowSize == nil)
        #expect(layout.placements.isEmpty)
        // The main window has 1200 of the 1600 beside the dock, for Mudlet's 800
        #expect(rectOf("chat", layout) == PxRect(400, 0, 600, 500))
    }

    @Test func windowsAreCutToTheirAreaAndToTheirParentsAndHiddenOnesLeftOut() throws {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.userWindow, x: 700, y: 0, w: 200, h: 100),
                scriptWindow("inside", x: 0, y: 0, w: 200, h: 50, parent: "box", parentKind: WindowKind.userWindow),
                scriptWindow("hidden", x: 0, y: 0, w: 10, h: 10, shown: false)
            ),
            area(1600, 1000, fitted: true)
        )
        #expect(rectOf("box", layout) == PxRect(1400, 0, 200, 200))
        let inside = try #require(layout.windows.first { $0.window.name == "inside" })
        #expect(inside.rect == PxRect(1400, 0, 200, 100))
        #expect(inside.full == PxRect(1400, 0, 400, 100))
        #expect(!layout.windows.contains { $0.window.name == "hidden" })
    }

    @Test func aScrollBoxsWindowsPastItsEdgeArePlacedInItsContentToScrollTo() throws {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.scrollBox, x: 100, y: 50, w: 200, h: 100),
                inBox("top", x: 0, y: 0, w: 200, h: 50),
                inBox("below", x: 0, y: 150, w: 200, h: 50),
                inBox("beside", WindowKind.label, x: 250, y: 0, w: 50, h: 50),
                scriptWindow("over", x: 100, y: 50, w: 10, h: 10, stack: 1)
            ),
            area(1600, 1000, fitted: true)
        )
        // The box shows its own 200 by 100; its windows scroll in the 300 by 200 they take, from its top left
        let box = try #require(layout.windows.first { $0.window.name == "box" })
        #expect(box.rect == PxRect(200, 100, 400, 200))
        #expect(box.content == PxRect(200, 100, 600, 400))
        #expect(box.scrollBox == nil)
        // Placed as the box at its top left would show them, not cut to it, and marked as scrolling in it
        let below = try #require(layout.windows.first { $0.window.name == "below" })
        #expect(below.rect == PxRect(200, 400, 400, 100))
        #expect(below.full == below.rect)
        #expect(rectOf("beside", layout) == PxRect(700, 100, 100, 100))
        #expect(layout.windows.map(\.window.name) == ["box", "top", "below", "beside", "over"])
        #expect(layout.windows.map(\.scrollBox?.name) == [nil, "box", "box", "box", nil])
        #expect(!layout.windows.contains { $0.window.kind != WindowKind.scrollBox && $0.content != nil })
    }

    @Test func aScrollBoxsContentIsSizedAsQtSizesItsWidget() {
        func content(_ inside: ScriptWindowInfo...) -> PxRect? {
            let box = scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 200, h: 100)
            var state = ScriptWindows().afterWindows([box] + inside, labels: [], textBoxes: []).afterMainArea(main(800, 500, 100, 25, 0, 0, 800, 500))
            state.charWidth = font
            return WindowLayout.of(state, area(1600, 1000, fitted: true)).windows.first { $0.window.name == "box" }?.content
        }
        // As far past the children as they are from its top left, at the scale of 2
        #expect(content(inBox("a", x: 10, y: 10, w: 100, h: 100)) == PxRect(0, 0, 240, 240))
        // A hidden child, and one of no size, do not count
        #expect(
            content(inBox("a", x: 20, y: 0, w: 100, h: 50), inBox("hidden", h: 400, shown: false), inBox("none", w: 0, h: 0))
                == PxRect(0, 0, 280, 100)
        )
        // One at a negative place counts, but takes from the far edge as much as it lies before the near one
        #expect(content(inBox("left", x: -50, y: 0, w: 100, h: 50), inBox("wide", x: 0, y: 0, w: 300, h: 50)) == PxRect(0, 0, 500, 100))
        // A box with nothing shown in it does not scroll
        #expect(content() == PxRect(0, 0, 400, 200))
        #expect(content(inBox("hidden", shown: false)) == PxRect(0, 0, 400, 200))
    }

    @Test func aScrollBoxsWindowsAreCutToItsContent() {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 200, h: 100),
                inBox("left", x: -50, y: 0, w: 100, h: 50),
                inBox("wide", x: 0, y: 0, w: 300, h: 50),
                scriptWindow("box2", WindowKind.scrollBox, x: 0, y: 200, w: 200, h: 100),
                inBox("nowhere", x: -50, y: -20, w: 100, h: 50, box: "box2")
            ),
            area(1600, 1000, fitted: true)
        )
        // Qt's widget is 250 wide, so what lies before it and past it never shows
        #expect(rectOf("left", layout) == PxRect(0, 0, 100, 100))
        #expect(rectOf("wide", layout) == PxRect(0, 0, 500, 100))
        // One child before both edges leaves the widget no width, and nothing in it shows
        #expect(!layout.windows.contains { $0.window.name == "nowhere" })
    }

    @Test func aScrollBoxsContentEndsAtTheLargestSide() {
        // Windows a script put far out: the content ends at maxContentPx, and they are cut to it
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 200, h: 100),
                inBox("tall", x: 0, y: 0, w: 100, h: 500_000_000),
                inBox("away", x: 900_000_000, y: 0, w: 100, h: 100)
            ),
            area(1600, 1000, fitted: true)
        )
        #expect(layout.windows.first { $0.window.name == "box" }?.content == PxRect(0, 0, maxContentPx, maxContentPx))
        #expect(rectOf("tall", layout) == PxRect(0, 0, 200, maxContentPx))
        #expect(!layout.windows.contains { $0.window.name == "away" })
    }

    @Test func aScrollBoxWithNothingToSizeItsContentEndsAtTheLargestSideToo() {
        // The content is then the box's own area, which a script sizes as well
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 20_000_000, h: 100),
                scriptWindow("box2", WindowKind.scrollBox, x: 0, y: 200, w: 100, h: 20_000_000),
                inBox("nowhere", x: -50, y: 0, w: 20, h: 50, box: "box2")
            ),
            area(1600, 1000, fitted: true)
        )
        #expect(layout.windows.first { $0.window.name == "box" }?.content == PxRect(0, 0, maxContentPx, 200))
        #expect(layout.windows.first { $0.window.name == "box2" }?.content == PxRect(0, 400, 200, maxContentPx))
    }

    @Test func aScrollBoxsContentIsSizedByWindowsWhoseFarEdgeIsPastAnInt32() {
        // x + w is past an Int32 here, as Qt's are, and y + h once the top is added: the content is large, not the box's
        // own area
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 200, h: 100),
                inBox("far", x: 1_000_000_000, y: 1_000_000_000, w: 2_000_000_000, h: 1_000_000_000)
            ),
            area(1600, 1000, fitted: true)
        )
        #expect(layout.windows.first { $0.window.name == "box" }?.content == PxRect(0, 0, maxContentPx, maxContentPx))
    }

    @Test func windowsInAScrollBoxAreDrawnInItFromItsContentsTopLeftAndBoxesInBoxesToo() throws {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("outer", WindowKind.scrollBox, x: 100, y: 50, w: 200, h: 100),
                inBox("inner", WindowKind.scrollBox, x: 0, y: 150, w: 100, h: 50, box: "outer"),
                inBox("deep", WindowKind.label, x: 0, y: 80, w: 100, h: 20, box: "inner"),
                inBox("label", WindowKind.label, x: 10, y: 10, w: 20, h: 20, box: "outer"),
                scriptWindow("after")
            ),
            area(1600, 1000, fitted: true)
        )
        // The inner box is in the outer's content, below what it shows, and its label in the inner's, below what it shows
        #expect(layout.windows.map(\.scrollBox?.name) == [nil, "outer", "inner", "outer", nil])
        #expect(rectOf("inner", layout) == PxRect(200, 400, 200, 100))
        #expect(rectOf("deep", layout) == PxRect(200, 560, 200, 40))

        let drawn = DrawnWindow.of(layout.windows)
        #expect(drawn.map(\.placed.window.name) == ["outer", "after"])
        let outer = drawn[0]
        #expect(outer.placed.rect == PxRect(200, 100, 400, 200))
        #expect(outer.scrolled.map(\.placed.window.name) == ["inner", "label"])
        let inner = outer.scrolled[0]
        // From the top left of the outer box's content, then of the inner's
        #expect(inner.placed.rect == PxRect(0, 300, 200, 100))
        #expect(inner.placed.content == PxRect(0, 300, 200, 360))
        #expect(outer.scrolled[1].placed.rect == PxRect(20, 20, 40, 40))
        #expect(inner.scrolled.map(\.placed.rect) == [PxRect(0, 160, 200, 40)])
        #expect(drawn[1].scrolled.isEmpty)
    }

    @Test func aScrollBoxInAPageScrollsInThePane() throws {
        let layout = WindowLayout.of(
            state(
                main(800, 400, 100, 25, 0, 0, 800, 400),
                scriptWindow("side", WindowKind.userWindow, w: 200, h: 375, dock: dock("right", title: "Side")),
                scriptWindow("box", WindowKind.scrollBox, x: 0, y: 0, w: 200, h: 100, parent: "side", parentKind: WindowKind.userWindow),
                inBox("far", WindowKind.label, x: 0, y: 500, w: 200, h: 50)
            ),
            area(800, 1600, fitted: false, selectedPage: WindowKey("side", WindowKind.userWindow))
        )
        // The page fills the pane below its header, 800 by 1500 for the window's 200 by 375, 4 to a pixel; the label is
        // far below the pane
        let far = try #require(layout.paneWindows.first { $0.window.name == "far" })
        #expect(far.scrollBox == WindowKey("box", WindowKind.scrollBox))
        let box = try #require(DrawnWindow.of(layout.paneWindows).first { $0.placed.window.name == "box" })
        #expect(box.scrolled.map(\.placed.rect) == [PxRect(0, 2000, 800, 200)])
    }

    @Test func parentsComeBeforeTheirChildrenAndSiblingsByStackWithoutConsolesOwnCommandLines() {
        let layout = WindowLayout.of(
            state(
                main(800, 500, 100, 25, 0, 0, 800, 500),
                scriptWindow("high", stack: 1),
                scriptWindow("low", stack: 0),
                scriptWindow("high", WindowKind.commandLine, w: 0, h: 0, parent: "high", parentKind: WindowKind.miniConsole),
                scriptWindow("inLow", WindowKind.label, w: 10, h: 10, parent: "low", parentKind: WindowKind.miniConsole),
                scriptWindow("alsoLow", stack: 0)
            ),
            area(1600, 1000, fitted: true)
        )
        // Siblings of one stack keep the engine's order
        #expect(layout.windows.map(\.window.name) == ["low", "inLow", "alsoLow", "high"])
    }

    @Test func aMapInTheMainAreaIsPlacedAsAnyWindowAndADockedOneIsAPage() {
        let area = main(800, 500, 100, 25, 0, 0, 600, 500)
        let geyser = scriptWindow("mapper", WindowKind.mapper, x: 600, y: 0, w: 200, h: 250)
        let fitted = WindowLayout.of(state(area, geyser), self.area(1600, 1000, fitted: true))
        #expect(rectOf("mapper", fitted) == PxRect(1200, 0, 400, 500))
        #expect(fitted.pages.isEmpty)

        // openMapWidget()'s, a dock the size of the main window, in either layout
        let docked = scriptWindow("mapper", WindowKind.mapper, w: 800, h: 500, inDock: true)
        for isFitted in [true, false] {
            let layout = WindowLayout.of(state(area, docked), self.area(1600, 1000, fitted: isFitted, selectedPage: docked.key))
            #expect(layout.windows.isEmpty)
            #expect(layout.pages == [docked])
            #expect(layout.paneWindows.map(\.window) == [docked])
        }
        // Hidden, as by closeMapWidget(), it is no page
        let closed = scriptWindow("mapper", WindowKind.mapper, w: 800, h: 500, shown: false, inDock: true)
        #expect(WindowLayout.of(state(area, closed), self.area(1600, 1000, fitted: true)).pages.isEmpty)
    }

    @Test func stackedAMapBesideTheTextIsAPageAsAConsoleThereIs() {
        let layout = WindowLayout.of(
            state(main(1000, 500, 100, 25, 100, 50, 800, 400), scriptWindow("mapper", WindowKind.mapper, x: 900, y: 50, w: 100, h: 400)),
            area(800, 1600, fitted: false)
        )
        #expect(layout.pages.map(\.name) == ["mapper"])
        #expect(layout.windows.isEmpty)
    }

    @Test func aMapperIsDrawnOnlyWhereItIsPlacedOrItsPageIsOpenNotWhileItIsATabAlone() {
        let area = main(1000, 500, 100, 25, 100, 50, 800, 400)
        // Beside the text, as the starter UI's map is: in the stacked layout a page, drawn only while it is open
        let beside = scriptWindow("mapper", WindowKind.mapper, x: 900, y: 50, w: 100, h: 400)
        #expect(!WindowLayout.of(state(area, beside), self.area(800, 1600, fitted: false)).mapperDrawn)
        #expect(WindowLayout.of(state(area, beside), self.area(800, 1600, fitted: false, selectedPage: beside.key)).mapperDrawn)
        // Fitted, it is placed beside the text
        #expect(WindowLayout.of(state(area, beside), self.area(1600, 1000, fitted: true)).mapperDrawn)
        // openMapWidget()'s, a page in either layout
        let docked = scriptWindow("mapper", WindowKind.mapper, w: 1000, h: 500, inDock: true)
        for isFitted in [true, false] {
            #expect(!WindowLayout.of(state(area, docked), self.area(1600, 1000, fitted: isFitted)).mapperDrawn)
            #expect(WindowLayout.of(state(area, docked), self.area(1600, 1000, fitted: isFitted, selectedPage: docked.key)).mapperDrawn)
        }
        // Inside a page that is open, as in a docked user window's
        let panel = scriptWindow("panel", WindowKind.userWindow, w: 300, h: 500, inDock: true)
        let inDock = scriptWindow("mapper", WindowKind.mapper, w: 300, h: 250, parent: "panel", parentKind: WindowKind.userWindow)
        #expect(!WindowLayout.of(state(area, panel, inDock), self.area(800, 1600, fitted: false)).mapperDrawn)
        #expect(WindowLayout.of(state(area, panel, inDock), self.area(800, 1600, fitted: false, selectedPage: panel.key)).mapperDrawn)
        // Hidden, or cut away entirely, it is not drawn
        let hidden = scriptWindow("mapper", WindowKind.mapper, x: 900, y: 50, w: 100, h: 400, shown: false)
        #expect(!WindowLayout.of(state(area, hidden), self.area(1600, 1000, fitted: true)).mapperDrawn)
        let away = scriptWindow("mapper", WindowKind.mapper, x: 2000, y: 50, w: 100, h: 400)
        #expect(!WindowLayout.of(state(area, away), self.area(1600, 1000, fitted: true)).mapperDrawn)
    }

    // A titled MXP frame at y in the main area, 200 by 270 below its tab header, its pages "tabs" (its own console),
    // "chat" and "log", with the one at current in front
    private func frameWithTabs(current: Int, x: Int = 0, y: Int = 30) -> [ScriptWindowInfo] {
        let names = ["tabs", "chat", "log"]
        let tabs = ScriptWindowInfo.FrameTabs(pages: names, titles: ["Tabs", "Chat", "Log"], current: current)
        return names.enumerated().map { i, name in
            scriptWindow(name, WindowKind.mxpFrame, x: x, y: y, w: 200, h: 270, shown: i == current, frameTabs: i == 0 ? tabs : nil)
        }
    }

    private func state(_ area: MainArea, _ windows: [ScriptWindowInfo]) -> ScriptWindows {
        var state = ScriptWindows().afterWindows(windows, labels: [], textBoxes: []).afterMainArea(area)
        state.charWidth = font
        return state
    }

    @Test func anMxpFramesTabsGoAboveThePageInFrontAtLeastAHeaderTallAndInsideTheArea() throws {
        let area = main(800, 500, 100, 25, 200, 0, 600, 500)
        let low = WindowLayout.of(state(area, frameWithTabs(current: 1, y: 230)), self.area(1600, 1000, fitted: true))
        // Only the page in front is drawn, the header frame not among them
        #expect(low.windows.map(\.window.name) == ["chat"])
        #expect(rectOf("chat", low) == PxRect(0, 460, 400, 540))
        let strip = try #require(low.frameTabs.first)
        #expect(low.frameTabs.count == 1)
        #expect(strip.frame.name == "tabs")
        #expect(strip.tabs.pages == ["tabs", "chat", "log"])
        #expect(strip.tabs.current == 1)
        // Mudlet's 30 pixels are 60 here, less than a header's 100
        #expect(strip.rect == PxRect(0, 360, 400, Self.header))
        // With a header less than them, they are as tall as Mudlet's scaled
        let scaled = WindowLayout.of(
            state(area, frameWithTabs(current: 1, y: 230)),
            WindowLayout.Area(w: 1600, h: 1000, fitted: true, appCharWidth: 16, headerHeight: 40)
        )
        #expect(scaled.frameTabs.map(\.rect) == [PxRect(0, 400, 400, 60)])
        // At the area's top they go over the page's top rather than above the area
        let high = WindowLayout.of(state(area, frameWithTabs(current: 0)), self.area(1600, 1000, fitted: true))
        #expect(high.windows.map(\.window.name) == ["tabs"])
        #expect(high.frameTabs.map(\.rect) == [PxRect(0, 0, 400, Self.header)])
        // A frame with no tabs has none drawn
        #expect(WindowLayout.of(state(area, scriptWindow("side", WindowKind.mxpFrame)), self.area(1600, 1000, fitted: true)).frameTabs.isEmpty)
    }

    @Test func stackedAPageInFrontOpensBelowItsTabsAndTheOneBroughtForwardStaysOpen() throws {
        // The frame in the left border, so a page
        let area = main(1000, 500, 100, 25, 300, 50, 600, 400)
        let chat = WindowKey("chat", WindowKind.mxpFrame)
        let layout = WindowLayout.of(state(area, frameWithTabs(current: 1, y: 80)), self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(layout.pages.map(\.name) == ["chat"])
        #expect(layout.selectedPage == chat)
        #expect(layout.frameTabs.isEmpty)
        #expect(layout.pane == PxRect(0, 40, 800, 1520))
        // The tabs at the top of the pane below its header, the page below them
        let strip = try #require(layout.paneFrameTabs.first)
        #expect(layout.paneFrameTabs.count == 1)
        #expect(strip.rect == PxRect(0, 140, 800, Self.header))
        #expect(strip.frame.name == "tabs")
        #expect(layout.paneWindows.map(\.rect) == [PxRect(0, 240, 800, 1320)])

        // "log" brought forward: still open, as the page in front
        let forward = WindowLayout.of(state(area, frameWithTabs(current: 2, y: 80)), self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(forward.pages.map(\.name) == ["log"])
        #expect(forward.selectedPage == WindowKey("log", WindowKind.mxpFrame))
        #expect(forward.paneWindows.map(\.window.name) == ["log"])
        #expect(forward.paneFrameTabs.map(\.tabs.current) == [2])

        // A page that is gone, and no other page of tabs, is open no more
        let gone = WindowLayout.of(state(area, []), self.area(800, 1600, fitted: false, selectedPage: chat))
        #expect(gone.selectedPage == nil)
        #expect(gone.pane == nil)
        #expect(gone.paneFrameTabs.isEmpty)
    }

    // A titled MXP frame "inner" opened in the frame "outer", its pages "inner" (its own console) and "innerPage", the
    // latter in front, each at y in outer, 200 by h below the tabs
    private func nestedFrameWithTabs(y: Int, h: Int) -> [ScriptWindowInfo] {
        let tabs = ScriptWindowInfo.FrameTabs(pages: ["inner", "innerPage"], titles: ["Inner", "Page"], current: 1)
        return ["inner", "innerPage"].enumerated().map { i, name in
            scriptWindow(
                name, WindowKind.mxpFrame, x: 0, y: y, w: 200, h: h, parent: "outer", parentKind: WindowKind.mxpFrame, shown: i == 1,
                frameTabs: i == 0 ? tabs : nil
            )
        }
    }

    @Test func theTabsOfAFrameOpenedInAnotherGoAboveItsPageInsideThatFrameFittedOrInThePane() throws {
        // Fitted, outer in the main area's left border, 2 screen pixels to each of Mudlet's: the tabs may go above the
        // page, inside outer
        let outer = scriptWindow("outer", WindowKind.mxpFrame, x: 0, y: 0, w: 200, h: 500)
        let fitted = WindowLayout.of(
            state(main(800, 500, 100, 25, 200, 0, 600, 500), [outer] + nestedFrameWithTabs(y: 230, h: 270)),
            area(1600, 1000, fitted: true)
        )
        #expect(fitted.windows.map(\.window.name) == ["outer", "innerPage"])
        #expect(rectOf("innerPage", fitted) == PxRect(0, 460, 400, 540))
        #expect(fitted.frameTabs.map(\.frame.name) == ["inner"])
        #expect(fitted.frameTabs.map(\.rect) == [PxRect(0, 360, 400, Self.header)])

        // Stacked, outer is a page, its frame's tabs above its page in the pane: 4 by 5 screen pixels to each of outer's
        let tall = scriptWindow("outer", WindowKind.mxpFrame, x: 0, y: 80, w: 200, h: 284)
        let stacked = WindowLayout.of(
            state(main(1000, 500, 100, 25, 300, 50, 600, 400), [tall] + nestedFrameWithTabs(y: 130, h: 140)),
            area(800, 1600, fitted: false, selectedPage: outer.key)
        )
        #expect(stacked.pages.map(\.name) == ["outer"])
        #expect(stacked.frameTabs.isEmpty)
        #expect(stacked.paneWindows.map(\.window.name) == ["outer", "innerPage"])
        #expect(stacked.paneWindows[1].rect == PxRect(0, 790, 800, 700))
        // Mudlet's 30 pixels are 150 here
        #expect(stacked.paneFrameTabs.map(\.frame.name) == ["inner"])
        #expect(stacked.paneFrameTabs.map(\.rect) == [PxRect(0, 640, 800, 150)])
    }
}
