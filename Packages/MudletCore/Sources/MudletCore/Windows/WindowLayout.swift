import Foundation

/// The most pixels a scroll box's content has on a side, whatever a script's geometry asks: past 2^24 a Float, which
/// the GPU draws in, no longer holds every whole pixel. Android's Compose refuses a larger one, so the two agree.
public let maxContentPx = 16_777_215.0

/// Where the app put a user window, in Mudlet's pixels from the game area's top left: what IEngine.placeUserWindow
/// takes
public struct Placement: Sendable, Hashable {
    public var geometry: Rect
    public var floating: Bool

    public init(geometry: Rect, floating: Bool) {
        self.geometry = geometry
        self.floating = floating
    }
}

/// A window to draw at rect, cut to what its parents show; full is where it is before that cut. A window in a scroll
/// box is placed as it is with the box scrolled to its top left, and cut to the box's content, not to what of the box
/// shows: scrollBox is the innermost box it scrolls in. A scroll box's content is the area its windows scroll in.
public struct PlacedWindow: Sendable, Hashable {
    public var window: ScriptWindowInfo
    public var rect: PxRect
    public var full: PxRect
    public var scrollBox: WindowKey?
    public var content: PxRect?

    public init(window: ScriptWindowInfo, rect: PxRect, full: PxRect, scrollBox: WindowKey? = nil, content: PxRect? = nil) {
        self.window = window
        self.rect = rect
        self.full = full
        self.scrollBox = scrollBox
        self.content = content
    }

    /// This window, its content too, moved dx across and dy down
    public func offset(_ dx: Double, _ dy: Double) -> PlacedWindow {
        PlacedWindow(window: window, rect: rect.offset(dx, dy), full: full.offset(dx, dy), scrollBox: scrollBox, content: content?.offset(dx, dy))
    }
}

/// A window as drawn: placed in what holds it, the game area or, for a window in a scroll box, the box's content from
/// its top left; for a scroll box, the windows that scroll in it, the same way, in the order WindowLayout gives them.
public struct DrawnWindow: Sendable, Hashable {
    public var placed: PlacedWindow
    public var scrolled: [DrawnWindow]

    public init(placed: PlacedWindow, scrolled: [DrawnWindow] = []) {
        self.placed = placed
        self.scrolled = scrolled
    }

    /// windows, as WindowLayout places them, with those in a scroll box under it instead of after it
    public static func of(_ windows: [PlacedWindow]) -> [DrawnWindow] {
        // Those in no scroll box are under the nil key
        let byBox = Dictionary(grouping: windows, by: \.scrollBox)
        func drawn(_ placed: PlacedWindow, _ dx: Double, _ dy: Double) -> DrawnWindow {
            let scrolled = placed.content.map { content in
                (byBox[placed.window.key] ?? []).map { drawn($0, content.x, content.y) }
            } ?? []
            return DrawnWindow(placed: placed.offset(-dx, -dy), scrolled: scrolled)
        }
        return (byBox[nil] ?? []).map { drawn($0, 0, 0) }
    }
}

/// A docked user window's title row, with its close button, above its content
public struct DockHeader: Sendable, Hashable {
    public var window: ScriptWindowInfo
    public var rect: PxRect

    public init(window: ScriptWindowInfo, rect: PxRect) {
        self.window = window
        self.rect = rect
    }
}

/// An MXP frame's tab header (ScriptWindowInfo.frameTabs), drawn at rect along the top of the page in front, or of the
/// pane that page is open in
public struct FrameTabStrip: Sendable, Hashable {
    public var frame: ScriptWindowInfo
    public var tabs: ScriptWindowInfo.FrameTabs
    public var rect: PxRect

    public init(frame: ScriptWindowInfo, tabs: ScriptWindowInfo.FrameTabs, rect: PxRect) {
        self.frame = frame
        self.tabs = tabs
        self.rect = rect
    }
}

/// The fitted layout, or the stacked; auto picks fitted from WindowLayout.fittedMinWidth up
public enum LayoutMode: Sendable, Hashable {
    case auto, fitted, stacked
}

/// Where the game screen draws the main console and the script windows (Android's docs/phase-f.md, "Layout"). Made by
/// of(_:_:).
///
/// Fitted, the main window's area is drawn as on the desktop, scaled: the console in mainArea's text rectangle, the
/// area's windows over it, docked user windows in columns or rows beside it. Stacked, Mudlet is given the area's size
/// in landscape; the console fills the width, with the windows over its text over it, those of the top and bottom
/// borders above and below it, and the consoles and maps of the left and right borders and the docks are pages. A page
/// shows in a pane over the console, chosen by the window switcher; floating user windows, docks beyond the room for
/// them, and the docked map are pages in either layout.
///
/// Only the page in front of an MXP frame's tab header is shown, so only it is placed, with the header's tabs above it.
/// A scroll box's windows are placed in its content, which scrolls under it; DrawnWindow.of nests them under it, to be
/// drawn in it.
public struct WindowLayout: Sendable, Hashable {
    public var fitted: Bool
    /// Screen pixels per Mudlet pixel: the app console's character width over Mudlet's; nil while Mudlet's is unknown
    public var scale: Double?
    /// What to give Mudlet with setMainWindowSize; nil while scale is
    public var mainWindowSize: Size?
    public var console: PxRect
    /// The main window's area: the console and the borders around it, which `setBorderColor()` colours. Fitted, what
    /// the docks leave; stacked, the whole area.
    public var main: PxRect
    /// Every window to draw outside the pane, children after their parents, each parent's by stackOrder
    public var windows: [PlacedWindow]
    public var dockHeaders: [DockHeader]
    /// The windows the switcher offers, in the engine's order
    public var pages: [ScriptWindowInfo]
    /// The selected page's pane, its header row at the top, or nil for no page selected
    public var pane: PxRect?
    /// The selected page's window and its children, inside pane below the header, and below its paneFrameTabs; a
    /// scroll box's windows may lie past it, in the box's content
    public var paneWindows: [PlacedWindow]
    /// Where the user windows are, by name, for placeUserWindow; empty while scale is nil
    public var placements: [String: Placement]
    /// The tab headers of the MXP frames in windows, each above the page in front, drawn over the windows
    public var frameTabs: [FrameTabStrip]
    /// The tab headers drawn in the pane: first that of the MXP frame whose page in front is open in it, at its top
    /// below its header, then those of the MXP frames in paneWindows, each above its page in front
    public var paneFrameTabs: [FrameTabStrip]
    /// The page open in the pane: Area.selectedPage, or, for a page of an MXP frame's tabs that another page has come
    /// in front of, that one; nil for none
    public var selectedPage: WindowKey?

    /// Whether a script's mapper window is on the screen: placed outside the pane, or in it as or in the open page. A
    /// mapper that is a page no one opened, its tab the only sign of it, is not.
    public var mapperDrawn: Bool {
        (windows + paneWindows).contains { $0.window.kind == WindowKind.mapper }
    }

    /// Whether a console a script made covers all of the main console's text, as the starter UI's open chat tab does in
    /// a compact main window, so that the main console is out of sight
    public var consoleCovered: Bool {
        windows.contains { $0.scrollBox == nil && ScriptWindows.consoleKinds.contains($0.window.kind) && $0.rect.contains(console) }
    }

    /// What setMainWindowDevice gives at density pixels per point, by which Mudlet divides mainWindowSize for scripts:
    /// stacked, the landscape window it is given, not the area's shape. A mouse (or trackpad) makes the pointer fine and
    /// able to hover. Nil while scale is.
    public func device(density: Double, mouse: Bool) -> MainWindowDevice? {
        guard let scale, density > 0 else { return nil }
        return MainWindowDevice(
            coarsePointer: !mouse,
            hover: mouse,
            devicePixelRatio: density,
            // Rounded, as the console's measured character width wavers and each change of it would be a new device
            pixelScale: Double(max(Self.roundToInt(density / scale * Self.pixelScaleSteps), 1)) / Self.pixelScaleSteps
        )
    }

    /// The size of the game area, in pixels, and what the layout depends on from the app
    public struct Area: Sendable, Hashable {
        public var w: Double
        public var h: Double
        public var fitted: Bool
        /// The width of a character of the app's console, in pixels
        public var appCharWidth: Double
        /// The height of a dock's title row, of the pane's header and the least of an MXP frame's tab header
        public var headerHeight: Double
        public var selectedPage: WindowKey?

        public init(w: Double, h: Double, fitted: Bool, appCharWidth: Double, headerHeight: Double, selectedPage: WindowKey? = nil) {
            self.w = w
            self.h = h
            self.fitted = fitted
            self.appCharWidth = appCharWidth
            self.headerHeight = headerHeight
            self.selectedPage = selectedPage
        }
    }

    /// The narrowest game area, in points, that LayoutMode.auto draws fitted, as Android's 600 dp
    public static let fittedMinWidth = 600.0

    private static let pixelScaleSteps = 1000.0

    /// Docks take up to this share of the area's width (left and right) or height (top and bottom)
    private static let dockShare = 0.25
    private static let maxDocksPerAxis = 2

    // Stacked, the windows above and below the console take at most this share of the area's height
    private static let maxBandsShare = 0.5

    // The height of an MXP frame's tab header in Mudlet's pixels, which its pages' geometry is below
    private static let frameTabsHeight = 30.0

    /// Whether mode draws a game area width points wide fitted. Auto draws an adaptive profile, one whose scripts lay
    /// out for a main window of any shape, fitted at any width, as it needs no landscape window to keep its layout.
    public static func fitted(_ mode: LayoutMode, width: Double, adaptive: Bool = false) -> Bool {
        switch mode {
        case .fitted: true
        case .stacked: false
        case .auto: adaptive || width >= fittedMinWidth
        }
    }

    public static func of(_ state: ScriptWindows, _ area: Area) -> WindowLayout {
        let whole = PxRect(0, 0, area.w, area.h)
        let scale = state.charWidth.map { area.appCharWidth / $0.estimate }.flatMap { $0 > 0 && area.w > 0 && area.h > 0 ? $0 : nil }
        let tree = Tree(state.windows)
        var pages: [ScriptWindowInfo] = []
        var placed: [PlacedWindow] = []
        // What may show of each window placed, for its tab header should it be an MXP frame's page
        var clips: [WindowKey: PxRect] = [:]
        var headers: [DockHeader] = []
        var placements: [String: Placement] = [:]
        let mainArea = state.mainArea.flatMap { $0.size.width > 0 && $0.size.height > 0 ? $0 : nil }
        let top = tree.children(nil)

        // full where the window would be, clip what may show of it
        func place(_ window: ScriptWindowInfo, _ full: PxRect, _ clip: PxRect) {
            guard let shown = full.intersect(clip) else { return }
            placed.append(PlacedWindow(window: window, rect: shown, full: full, content: tree.scrollContent(window, full)))
            clips[window.key] = clip
            tree.placeChildren(window, full, shown, &placed, &clips)
        }

        func placeUserWindow(_ window: ScriptWindowInfo, _ rect: PxRect) {
            guard let scale else { return }
            placements[window.name] = Placement(
                geometry: Rect(
                    x: roundToInt(rect.x / scale),
                    y: roundToInt(rect.y / scale),
                    width: max(roundToInt(rect.w / scale), 1),
                    height: max(roundToInt(rect.h / scale), 1)
                ),
                floating: window.dock?.floating ?? false
            )
        }

        let docks = top.filter { $0.inDock && $0.kind == WindowKind.userWindow && $0.shown }
        let inArea = top.filter { !$0.inDock && $0.shown }
        let console: PxRect
        let pane: PxRect
        let mainWindowSize: Size?
        if area.fitted {
            var main = whole
            var perAxis: [Bool: Int] = [:]
            for dock in docks {
                let side = dock.dock?.area ?? "right"
                let horizontal = side == "left" || side == "right"
                let n = perAxis[horizontal] ?? 0
                if dock.dock?.floating != false || n >= maxDocksPerAxis {
                    pages.append(dock)
                    continue
                }
                perAxis[horizontal] = n + 1
                let rect: PxRect
                switch side {
                case "left":
                    rect = PxRect(main.x, main.y, area.w * dockShare, main.h)
                    main = PxRect(rect.right, main.y, main.w - rect.w, main.h)
                case "top":
                    rect = PxRect(main.x, main.y, main.w, area.h * dockShare)
                    main = PxRect(main.x, rect.bottom, main.w, main.h - rect.h)
                case "bottom":
                    rect = PxRect(main.x, main.bottom - area.h * dockShare, main.w, area.h * dockShare)
                    main.h -= rect.h
                default:
                    rect = PxRect(main.right - area.w * dockShare, main.y, area.w * dockShare, main.h)
                    main.w -= rect.w
                }
                let header = PxRect(rect.x, rect.y, rect.w, min(area.headerHeight, rect.h))
                headers.append(DockHeader(window: dock, rect: header))
                let content = PxRect(rect.x, header.bottom, rect.w, rect.h - header.h)
                place(dock, content, content)
                placeUserWindow(dock, content)
            }
            let sx = mainArea.map { main.w / Double($0.size.width) } ?? scale ?? 1
            let sy = mainArea.map { main.h / Double($0.size.height) } ?? scale ?? 1
            console = mainArea.flatMap(textRect).flatMap { PxRect(main.x + $0.x * sx, main.y + $0.y * sy, $0.w * sx, $0.h * sy).intersect(main) } ?? main
            for window in inArea {
                let g = window.geometry
                place(window, PxRect(main.x + Double(g.x) * sx, main.y + Double(g.y) * sy, Double(g.width) * sx, Double(g.height) * sy), main)
            }
            pane = main
            mainWindowSize = scale.map { Size(width: max(roundToInt(main.w / $0), 1), height: max(roundToInt(main.h / $0), 1)) }
        } else {
            if let mainArea, let text = textRect(mainArea) {
                let areaW = Double(mainArea.size.width)
                let topBorder = text.y
                let bottomBorder = max(0, Double(mainArea.size.height) - text.bottom)
                var b = area.w / areaW
                if (topBorder + bottomBorder) * b > area.h * maxBandsShare { b = area.h * maxBandsShare / (topBorder + bottomBorder) }
                let bandX = (area.w - areaW * b) / 2
                let topBand = PxRect(0, 0, area.w, topBorder * b)
                console = PxRect(0, topBand.bottom, area.w, area.h - topBand.h - bottomBorder * b)
                let bottomBand = PxRect(0, console.bottom, area.w, bottomBorder * b)
                let t = area.w / text.w
                for window in inArea {
                    let x = Double(window.geometry.x)
                    let y = Double(window.geometry.y)
                    let w = Double(window.geometry.width)
                    let h = Double(window.geometry.height)
                    let cx = x + w / 2
                    let cy = y + h / 2
                    if cy < text.y {
                        place(window, PxRect(bandX + x * b, y * b, w * b, h * b), topBand)
                    } else if cy > text.bottom {
                        place(window, PxRect(bandX + x * b, bottomBand.y + (y - text.bottom) * b, w * b, h * b), bottomBand)
                    } else if cx < text.x || cx > text.right {
                        if ScriptWindows.consoleKinds.contains(window.kind) || window.kind == WindowKind.mapper { pages.append(window) }
                    } else {
                        // Over the text: kept at the top or the bottom of the console, whichever it is nearer
                        let atY = cy < text.y + text.h / 2 ? console.y + (y - text.y) * t : console.bottom - (text.bottom - y) * t
                        place(window, PxRect((x - text.x) * t, atY, w * t, h * t), console)
                    }
                }
            } else {
                console = whole
                let s = scale ?? 1
                for window in inArea {
                    let g = window.geometry
                    place(window, PxRect(Double(g.x) * s, Double(g.y) * s, Double(g.width) * s, Double(g.height) * s), whole)
                }
            }
            pane = console
            pages.append(contentsOf: docks)
            mainWindowSize = scale.map { Size(width: max(roundToInt(area.h / $0), 1), height: max(roundToInt(area.w / $0), 1)) }
        }

        // openMapWidget()'s map, a dock the main window's size, is a page in either layout
        pages.append(contentsOf: top.filter { $0.inDock && $0.kind == WindowKind.mapper && $0.shown })

        // A page's window fills the pane below its header
        let paneContent = PxRect(pane.x, pane.y + area.headerHeight, pane.w, max(0, pane.h - area.headerHeight))
        for page in pages where page.kind == WindowKind.userWindow { placeUserWindow(page, paneContent) }
        let tabHeaders = state.windows.compactMap { w in w.frameTabs.map { (w, $0) } }
        func headerShowing(_ page: ScriptWindowInfo) -> (ScriptWindowInfo, ScriptWindowInfo.FrameTabs)? {
            guard page.kind == WindowKind.mxpFrame else { return nil }
            return tabHeaders.first { front(of: $0.1) == page.name }
        }

        // The page now in front of the tabs that key is a page of, should another of them have come in front of it
        func frontPageOfTabsHolding(_ key: WindowKey) -> ScriptWindowInfo? {
            guard key.kind == WindowKind.mxpFrame,
                  let tabs = tabHeaders.first(where: { $0.1.pages.contains(key.name) })?.1,
                  let frontName = front(of: tabs) else { return nil }
            return pages.first { $0.key == WindowKey(frontName, WindowKind.mxpFrame) }
        }
        let selected = pages.first { $0.key == area.selectedPage } ?? area.selectedPage.flatMap(frontPageOfTabsHolding)

        // An MXP frame's tabs go above the page in front, as tall as Mudlet's scaled but never less than a header, and
        // no higher than the page may show
        func tabsAbove(_ p: PlacedWindow) -> FrameTabStrip? {
            guard let header = headerShowing(p.window) else { return nil }
            let pageH = Double(p.window.geometry.height)
            let h = max(area.headerHeight, pageH > 0 ? frameTabsHeight * p.full.h / pageH : frameTabsHeight)
            let top = clips[p.window.key]?.y ?? p.rect.y
            return FrameTabStrip(frame: header.0, tabs: header.1, rect: PxRect(p.rect.x, max(p.full.y - h, top), p.rect.w, h))
        }

        var paneWindows: [PlacedWindow] = []
        var paneFrameTabs: [FrameTabStrip] = []
        if let selected, paneContent.h > 0 {
            var content = paneContent
            if let header = headerShowing(selected), paneContent.h > area.headerHeight {
                paneFrameTabs.append(FrameTabStrip(frame: header.0, tabs: header.1, rect: PxRect(paneContent.x, paneContent.y, paneContent.w, area.headerHeight)))
                content = PxRect(paneContent.x, paneContent.y + area.headerHeight, paneContent.w, paneContent.h - area.headerHeight)
            }
            // No page is a scroll box today; one would keep its content, so DrawnWindow.of keeps its windows
            paneWindows.append(PlacedWindow(window: selected, rect: content, full: content, content: tree.scrollContent(selected, content)))
            tree.placeChildren(selected, content, content, &paneWindows, &clips)
            // Those of the frames opened in the page
            paneFrameTabs.append(contentsOf: paneWindows.dropFirst().compactMap(tabsAbove))
        }

        return WindowLayout(
            fitted: area.fitted,
            scale: scale,
            mainWindowSize: mainWindowSize,
            console: console,
            main: area.fitted ? pane : whole,
            windows: placed,
            dockHeaders: headers,
            pages: pages,
            pane: selected != nil ? pane : nil,
            paneWindows: paneWindows,
            placements: placements,
            frameTabs: placed.compactMap(tabsAbove),
            paneFrameTabs: paneFrameTabs,
            selectedPage: selected?.key
        )
    }

    private static func textRect(_ area: MainArea) -> PxRect? {
        let r = area.textRect
        return r.width > 0 && r.height > 0 ? PxRect(Double(r.x), Double(r.y), Double(r.width), Double(r.height)) : nil
    }

    private static func front(of tabs: ScriptWindowInfo.FrameTabs) -> String? {
        tabs.pages.indices.contains(tabs.current) ? tabs.pages[tabs.current] : nil
    }

    // Half up, as Kotlin's roundToInt, and within an Int32 as it is: Int(_:) traps on what does not fit
    static func roundToInt(_ x: Double) -> Int {
        if x.isNaN { return 0 }
        return Int(min(max((x + 0.5).rounded(.down), Double(Int32.min)), Double(Int32.max)))
    }

    // The windows by parent, each parent's by stackOrder, without the consoles' own command lines, which go along their
    // console's bottom
    private struct Tree {
        private let byParent: [WindowKey?: [ScriptWindowInfo]]

        init(_ windows: [ScriptWindowInfo]) {
            let drawn = windows.filter { !($0.kind == WindowKind.commandLine && ScriptWindows.consoleKinds.contains($0.parentKind)) }
            // By index too, as Swift's sort is not promised to be stable
            byParent = Dictionary(grouping: drawn.enumerated(), by: \.element.parentKey).mapValues { list in
                list.sorted { ($0.element.stackOrder, $0.offset) < ($1.element.stackOrder, $1.offset) }.map(\.element)
            }
        }

        func children(_ parent: WindowKey?) -> [ScriptWindowInfo] { byParent[parent] ?? [] }

        /// Adds parent's shown children, and theirs, as drawn in rect and cut to clip, and what may show of each to
        /// clips; scrollBox is the box parent scrolls in. A scroll box's children are cut to its content instead.
        func placeChildren(
            _ parent: ScriptWindowInfo,
            _ rect: PxRect,
            _ clip: PxRect,
            _ out: inout [PlacedWindow],
            _ clips: inout [WindowKey: PxRect],
            scrollBox: WindowKey? = nil
        ) {
            let sx = parent.geometry.width > 0 ? rect.w / Double(parent.geometry.width) : 1
            let sy = parent.geometry.height > 0 ? rect.h / Double(parent.geometry.height) : 1
            let content = scrollContent(parent, rect)
            let childClip = content ?? clip
            let box = content != nil ? parent.key : scrollBox
            for child in children(parent.key) where child.shown {
                let g = child.geometry
                let full = PxRect(rect.x + Double(g.x) * sx, rect.y + Double(g.y) * sy, Double(g.width) * sx, Double(g.height) * sy)
                guard let shown = full.intersect(childClip) else { continue }
                out.append(PlacedWindow(window: child, rect: shown, full: full, scrollBox: box, content: scrollContent(child, full)))
                clips[child.key] = childClip
                placeChildren(child, full, shown, &out, &clips, scrollBox: box)
            }
        }

        /// The area a scroll box drawn at rect scrolls its windows in, from the box's top left, or nil for a window that
        /// is not a scroll box. Mudlet's `TScrollBox` is a `QScrollArea` whose widget calls `adjustSize()` as a child
        /// moves, resizes, shows or hides: with no layout, that sizes it to the rectangle of the children not hidden and
        /// not of no size, grown by as much again as that rectangle's top left is from the widget's, which counts a child
        /// at a negative place but leaves it where no scroll reaches. One with no such child has the box's own area and
        /// does not scroll here. The content is no larger than maxContentPx on a side, the box's own area too, whatever a
        /// script's geometry asks.
        func scrollContent(_ box: ScriptWindowInfo, _ rect: PxRect) -> PxRect? {
            guard box.kind == WindowKind.scrollBox else { return nil }
            let sx = box.geometry.width > 0 ? rect.w / Double(box.geometry.width) : 1
            let sy = box.geometry.height > 0 ? rect.h / Double(box.geometry.height) : 1
            let inside = children(box.key).filter { $0.visible && ($0.geometry.width != 0 || $0.geometry.height != 0) }
            // The box's own size is a script's too
            let own = PxRect(rect.x, rect.y, min(rect.w, maxContentPx), min(rect.h, maxContentPx))
            guard let left = inside.map(\.geometry.x).min(), let top = inside.map(\.geometry.y).min() else { return own }
            // The rectangle's size and twice its top left: as far past its far edge as its near one is from the widget's
            let w = inside.map { $0.geometry.x + $0.geometry.width }.max()! + left
            let h = inside.map { $0.geometry.y + $0.geometry.height }.max()! + top
            return w < 0 || h < 0 ? own : PxRect(rect.x, rect.y, min(Double(w) * sx, maxContentPx), min(Double(h) * sy, maxContentPx))
        }
    }
}
