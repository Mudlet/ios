import Testing

@testable import MudletCore

/// A script's mapper window in a corner of the game area, and drawn over the windows it grows among: Android's
/// ScriptWindowsArea
struct ScriptMapperCornerTests {
    // Mudlet's characters 8 px wide and the app's 16: 2 points per Mudlet pixel
    private let font = CharWidth(7.9, 8.1)
    // A phone's game area in points, Mudlet's main window 200 by 300 pixels drawn at 2 points to the pixel
    private let area = LayoutRect(0, 0, 400, 600)

    private func w(
        _ name: String, _ kind: String = WindowKind.miniConsole, x: Int = 0, y: Int = 0, w: Int = 10, h: Int = 10,
        parent: String = "", parentKind: String = "", inDock: Bool = false
    ) -> ScriptWindowInfo {
        ScriptWindowInfo(
            name: name, kind: kind, parent: parent, parentKind: parentKind, geometry: Rect(x: x, y: y, width: w, height: h),
            visible: true, shown: true, stackOrder: 0, inDock: inDock, dock: nil)
    }

    private func layout(_ windows: ScriptWindowInfo..., selectedPage: WindowKey? = nil) -> WindowLayout {
        let main = MainArea(size: Size(width: 200, height: 300), grid: Size(width: 25, height: 15), textRect: Rect(x: 0, y: 0, width: 200, height: 300))
        return WindowLayout.of(
            ScriptWindows(windows: windows, mainArea: main, charWidth: font),
            WindowLayout.Area(w: 400, h: 600, fitted: true, appCharWidth: 16, headerHeight: 44, selectedPage: selectedPage))
    }

    @Test func aSmallMapperAtTheTopRightGrowsThereWithItsPanelUnderIt() throws {
        // 50 points square at the area's top right
        let mapper = w("mapper", WindowKind.mapper, x: 175, w: 25, h: 25)
        let placed = try #require(layout(mapper).mapperCorner(in: area))
        #expect(placed.key == mapper.key)
        #expect(placed.corner.map == PxRect(240, 0, 160, 160), "two fifths of the area's width, against its right edge")
        #expect(placed.corner.panel == PxRect(240, 160, 160, 160))
        #expect(placed.corner.below && placed.corner.right)
    }

    @Test func theMapStopsShortOfTheOtherWindowsAndDrawsOverThem() throws {
        let mapper = w("mapper", WindowKind.mapper, x: 175, w: 25, h: 25)
        // A console 40 points to the mapper's left, a label after the mapper
        let chat = w("chat", x: 125, w: 5, h: 5)
        let label = w("label", WindowKind.label, x: 0, y: 250, w: 20, h: 20)
        let windows = layout(chat, mapper, label)
        let placed = try #require(windows.mapperCorner(in: area))
        #expect(placed.corner.map.x >= 260, "short of the console's right edge, at 260: \(placed.corner.map)")
        #expect(placed.corner.map.w > 50, "grown all the same: \(placed.corner.map)")
        #expect(windows.drawn(mapperCorner: placed).map(\.placed.window.name) == ["chat", "label", "mapper"])
        #expect(windows.drawn(mapperCorner: nil).map(\.placed.window.name) == ["chat", "mapper", "label"], "where it has no corner")
    }

    @Test func aMapperInAScrollBoxOrAsAPageHasNoCorner() {
        #expect(layout(w("mapper", WindowKind.mapper, w: 25, h: 25)).mapperCorner(in: area) != nil, "out of both")
        let inBox = w("mapper", WindowKind.mapper, w: 25, h: 25, parent: "box", parentKind: WindowKind.scrollBox)
        #expect(layout(w("box", WindowKind.scrollBox, w: 50, h: 50), inBox).mapperCorner(in: area) == nil)
        let docked = w("mapper", WindowKind.mapper, w: 25, h: 25, inDock: true)
        let page = layout(docked, selectedPage: docked.key)
        #expect(page.mapperDrawn)
        #expect(page.mapperCorner(in: area) == nil, "a page fills the pane, under the map's own controls")
        #expect(layout(w("chat")).mapperCorner(in: area) == nil)
    }

    @Test func aMapperWithNoRoomForItsPanelIsDrawnWhereItIs() {
        #expect(layout(w("mapper", WindowKind.mapper, x: 100, w: 100, h: 250)).mapperCorner(in: area) != nil, "with a row")
        // As high as the area: no row is left under or over it for the panel
        #expect(layout(w("mapper", WindowKind.mapper, x: 100, w: 100, h: 300)).mapperCorner(in: area) == nil)
    }

    @Test func whileThereArePagesTheCornerIsAboveTheSwitchersRow() {
        let docked = w("docked", WindowKind.userWindow, inDock: true)
        // 560 points high at the top: a row for its panel is left under it in 652 points, not in 600
        let tall = w("mapper", WindowKind.mapper, x: 100, w: 100, h: 280)
        let paged = layout(tall, docked)
        #expect(paged.pages.map(\.name) == ["docked"])
        let above = paged.mapperArea(width: 400, height: 652, switcher: 52)
        #expect(above == LayoutRect(0, 0, 400, 600))
        #expect(paged.mapperCorner(in: above) == nil, "its panel would be under the switcher")
        #expect(layout(tall).mapperArea(width: 400, height: 652, switcher: 52) == LayoutRect(0, 0, 400, 652), "no row")
    }

    @Test func theMapStopsShortOfAFramesTabHeader() throws {
        let mapper = w("mapper", WindowKind.mapper, x: 175, w: 25, h: 25)
        // An MXP frame from 120 points down under the mapper, its tabs over it from 60
        var frame = w("frame", WindowKind.mxpFrame, x: 100, y: 60, w: 100, h: 100)
        frame.frameTabs = ScriptWindowInfo.FrameTabs(pages: ["frame"], titles: ["Frame"], current: 0)
        let windows = layout(mapper, frame)
        let tabs = try #require(windows.frameTabs.first?.rect)
        #expect(tabs == LayoutRect(200, 60, 200, 60))
        let placed = try #require(windows.mapperCorner(in: area))
        #expect(placed.corner.map.bottom <= tabs.y, "short of the tabs, not only the frame: \(placed.corner.map)")
        #expect(placed.corner.map.h > 50, "grown all the same: \(placed.corner.map)")
    }
}
