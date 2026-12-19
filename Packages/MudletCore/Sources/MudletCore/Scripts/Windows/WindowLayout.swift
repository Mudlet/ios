// Where the game screen draws the main console and the script windows: Android's protocol WindowLayout.kt (its
// docs/phase-f.md, "Layout"), in the game area's points rather than Android's pixels.

/// A rectangle in the game area's points, from its top left, or, for a window in a scroll box as DrawnWindow gives it,
/// from the top left of the box's content
public struct LayoutRect: Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public var right: Double { x + w }
    public var bottom: Double { y + h }

    /// The part of this inside other, or nil for none
    public func intersect(_ other: LayoutRect) -> LayoutRect? {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let r = min(right, other.right)
        let b = min(bottom, other.bottom)
        return r > left && b > top ? LayoutRect(left, top, r - left, b - top) : nil
    }

    /// Whether all of other lies inside this
    public func contains(_ other: LayoutRect) -> Bool {
        other.x >= x && other.y >= y && other.right <= right && other.bottom <= bottom
    }

    public func offset(_ dx: Double, _ dy: Double) -> LayoutRect { LayoutRect(x + dx, y + dy, w, h) }
}

/// Where the app put a user window, in Mudlet's pixels from the game area's top left: IEngine.placeUserWindow's
public struct Placement: Sendable, Hashable {
    public var geometry: Rect
    public var floating: Bool

    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int, floating: Bool) {
        geometry = Rect(x: x, y: y, width: w, height: h)
        self.floating = floating
    }
}

/// A window to draw at rect, cut to what its parents show; full is where it is before that cut. A window in a scroll
/// box is placed as it is with the box scrolled to its top left, and cut to the box's content: scrollBox is the
/// innermost box it scrolls in. A scroll box's content is the area its windows scroll in
public struct PlacedWindow: Sendable, Hashable {
    public var window: ScriptWindowInfo
    public var rect: LayoutRect
    public var full: LayoutRect
    public var scrollBox: WindowKey?
    public var content: LayoutRect?

    public init(_ window: ScriptWindowInfo, rect: LayoutRect, full: LayoutRect, scrollBox: WindowKey? = nil, content: LayoutRect? = nil) {
        self.window = window
        self.rect = rect
        self.full = full
        self.scrollBox = scrollBox
        self.content = content
    }

    func offset(_ dx: Double, _ dy: Double) -> PlacedWindow {
        PlacedWindow(window, rect: rect.offset(dx, dy), full: full.offset(dx, dy), scrollBox: scrollBox, content: content?.offset(dx, dy))
    }
}

/// A window as drawn: placed in what holds it, the game area or, for a window in a scroll box, the box's content from
/// its top left; for a scroll box, the windows that scroll in it, the same way
public struct DrawnWindow: Sendable, Hashable {
    public var placed: PlacedWindow
    public var scrolled: [DrawnWindow]

    /// windows, as WindowLayout places them, with those in a scroll box under it instead of after it
    public static func of(_ windows: [PlacedWindow]) -> [DrawnWindow] {
        let byBox = Dictionary(grouping: windows) { $0.scrollBox }
        func drawn(_ placed: PlacedWindow, _ dx: Double, _ dy: Double) -> DrawnWindow {
            let scrolled =
                placed.content.map { content in (byBox[placed.window.key] ?? []).map { drawn($0, content.x, content.y) } } ?? []
            return DrawnWindow(placed: placed.offset(-dx, -dy), scrolled: scrolled)
        }
        return (byBox[nil] ?? []).map { drawn($0, 0, 0) }
    }
}

/// A docked user window's title row, with its close button, above its content
public struct DockHeader: Sendable, Hashable {
    public var window: ScriptWindowInfo
    public var rect: LayoutRect
}

/// An MXP frame's tab header, drawn along the top of the page in front, or of the pane that page is open in
public struct FrameTabStrip: Sendable, Hashable {
    public var frame: ScriptWindowInfo
    public var tabs: ScriptWindowInfo.FrameTabs
    public var rect: LayoutRect
}

/// The fitted layout, or the stacked; auto picks fitted from WindowLayout.fittedMinWidth points up
public enum LayoutMode: Sendable, Hashable { case auto, fitted, stacked }

extension ScriptWindowInfo.FrameTabs {
    /// The page in front
    var front: String? { pages.indices.contains(current) ? pages[current] : nil }
}

/// Where the game screen draws the main console and the script windows.
///
/// Fitted, the main window's area is drawn as on the desktop, scaled: the console in mainArea's text rectangle, the
/// area's windows over it, docked user windows in columns or rows beside it. Stacked, Mudlet is given the area's size
/// in landscape; the console fills the width, with the windows over its text over it, those of the top and bottom
/// borders above and below it, and the consoles and maps of the left and right borders and the docks are pages. A page
/// shows in a pane over the console, chosen by the window switcher; floating user windows, docks beyond the room for
/// them, and the docked map are pages in either layout. Only the page in front of an MXP frame's tab header is placed,
/// with the header's tabs above it. A scroll box's windows are placed in its content, which scrolls under it.
public struct WindowLayout: Sendable, Hashable {
    public var fitted: Bool
    /// Points per Mudlet pixel: the app console's character width over Mudlet's; nil while Mudlet's is unknown
    public var scale: Double?
    /// What to give Mudlet with setMainWindowSize; nil while scale is
    public var mainWindowSize: Size?
    public var console: LayoutRect
    /// The console and the borders around it, which setBorderColor() colours: fitted, what the docks leave; stacked,
    /// the whole area
    public var main: LayoutRect
    /// Every window to draw outside the pane, children after their parents, each parent's by stack order
    public var windows: [PlacedWindow]
    public var dockHeaders: [DockHeader]
    /// The windows the switcher offers, in the engine's order
    public var pages: [ScriptWindowInfo]
    /// The selected page's pane, its header row at the top, or nil for no page selected
    public var pane: LayoutRect?
    /// The pane's header row, with the page's title and close button, at its top: Area.headerHeight tall, or the
    /// pane's height should it be less; nil with pane
    public var paneHeader: LayoutRect?
    /// The selected page's window and its children, inside pane below its header and its tab header
    public var paneWindows: [PlacedWindow]
    /// Where the user windows are, by name, for placeUserWindow; empty while scale is nil
    public var placements: [String: Placement]
    /// The tab headers of the MXP frames in windows, each above the page in front
    public var frameTabs: [FrameTabStrip]
    /// The tab headers drawn in the pane: that of the frame whose page is open in it, then those of the frames in
    /// paneWindows
    public var paneFrameTabs: [FrameTabStrip]
    /// The page open in the pane: Area.selectedPage, or, for a page of an MXP frame's tabs that another page has come
    /// in front of, that one
    public var selectedPage: WindowKey?

    /// The window of selectedPage, whose title the pane's header shows, though the pane may have no room for it
    public var openPage: ScriptWindowInfo? { pages.first { $0.key == selectedPage } }

    /// Whether a script's mapper window is on the screen: placed outside the pane, or in it as or in the open page
    public var mapperDrawn: Bool { (windows + paneWindows).contains { $0.window.kind == WindowKind.mapper } }

    /// Whether a console a script made covers all of the main console's text, as the starter UI's open chat tab does
    /// in a compact main window
    public var consoleCovered: Bool {
        windows.contains { $0.scrollBox == nil && WindowKind.consoles.contains($0.window.kind) && $0.rect.contains(console) }
    }

    /// What setMainWindowDevice gives at density pixels per point, by which Mudlet divides mainWindowSize for scripts.
    /// A pointer (mouse or trackpad) is fine and hovers. Nil while scale is
    public func device(density: Double, pointer: Bool) -> MainWindowDevice? {
        guard let scale, density > 0 else { return nil }
        // Rounded, as the console's measured character width wavers and each change of it would be a new device
        let pixelScale = max((1 / scale * Self.pixelScaleSteps).rounded(), 1) / Self.pixelScaleSteps
        return MainWindowDevice(coarsePointer: !pointer, hover: pointer, devicePixelRatio: density, pixelScale: pixelScale)
    }

    /// The size of the game area, in points, and what the layout depends on from the app
    public struct Area: Sendable, Hashable {
        public var w: Double
        public var h: Double
        public var fitted: Bool
        /// The width of a character of the app's console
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

    /// The narrowest game area, in points, that auto draws fitted
    public static let fittedMinWidth = 600.0
    private static let pixelScaleSteps = 1000.0

    /// Whether mode draws a game area width points wide fitted. Auto draws an adaptive profile, one whose scripts lay
    /// out for a main window of any shape, fitted at any width, as it needs no landscape window to keep its layout
    public static func fitted(_ mode: LayoutMode, width: Double, adaptive: Bool = false) -> Bool {
        switch mode {
        case .fitted: true
        case .stacked: false
        case .auto: adaptive || width >= fittedMinWidth
        }
    }

    public static func of(_ state: ScriptWindows, _ area: Area) -> WindowLayout {
        var builder = Builder(state, area)
        return builder.build()
    }
}

private struct Builder {
    let state: ScriptWindows
    let area: Area
    let tree: Tree
    let scale: Double?
    var pages: [ScriptWindowInfo] = []
    var placed: [PlacedWindow] = []
    // What may show of each window placed, for its tab header should it be an MXP frame's page
    var clips: [WindowKey: LayoutRect] = [:]
    var headers: [DockHeader] = []
    var placements: [String: Placement] = [:]

    typealias Area = WindowLayout.Area

    init(_ state: ScriptWindows, _ area: Area) {
        self.state = state
        self.area = area
        tree = Tree(state.windows)
        scale = state.charWidth.map { area.appCharWidth / $0.estimate }.flatMap { $0 > 0 && area.w > 0 && area.h > 0 ? $0 : nil }
    }

    // full where the window would be, clip what may show of it
    mutating func place(_ window: ScriptWindowInfo, _ full: LayoutRect, _ clip: LayoutRect) {
        guard let shown = full.intersect(clip) else { return }
        placed.append(PlacedWindow(window, rect: shown, full: full, content: tree.scrollContent(window, full)))
        clips[window.key] = clip
        tree.placeChildren(window, full, shown, &placed, &clips)
    }

    mutating func placeUserWindow(_ window: ScriptWindowInfo, _ rect: LayoutRect) {
        guard let scale else { return }
        placements[window.name] = Placement(
            Int((rect.x / scale).rounded()), Int((rect.y / scale).rounded()), max(Int((rect.w / scale).rounded()), 1),
            max(Int((rect.h / scale).rounded()), 1), floating: window.dock?.floating ?? false)
    }

    mutating func build() -> WindowLayout {
        let whole = LayoutRect(0, 0, area.w, area.h)
        let mainArea = state.mainArea.flatMap { $0.size.isEmpty ? nil : $0 }
        let top = tree.children(nil)
        let docks = top.filter { $0.inDock && $0.kind == WindowKind.userWindow && $0.shown }
        let inArea = top.filter { !$0.inDock && $0.shown }
        let console: LayoutRect
        let pane: LayoutRect
        let mainWindowSize: Size?
        if area.fitted {
            var main = whole
            var perAxis: [Bool: Int] = [:]
            for dock in docks {
                let side = dock.dock?.area ?? "right"
                let horizontal = side == "left" || side == "right"
                let n = perAxis[horizontal] ?? 0
                if dock.dock?.floating != false || n >= WindowLayoutLimits.maxDocksPerAxis {
                    pages.append(dock)
                    continue
                }
                perAxis[horizontal] = n + 1
                let share = WindowLayoutLimits.dockShare
                let rect: LayoutRect
                switch side {
                case "left":
                    rect = LayoutRect(main.x, main.y, area.w * share, main.h)
                    main = LayoutRect(rect.right, main.y, main.w - rect.w, main.h)
                case "top":
                    rect = LayoutRect(main.x, main.y, main.w, area.h * share)
                    main = LayoutRect(main.x, rect.bottom, main.w, main.h - rect.h)
                case "bottom":
                    rect = LayoutRect(main.x, main.bottom - area.h * share, main.w, area.h * share)
                    main.h -= rect.h
                default:
                    rect = LayoutRect(main.right - area.w * share, main.y, area.w * share, main.h)
                    main.w -= rect.w
                }
                let header = LayoutRect(rect.x, rect.y, rect.w, min(area.headerHeight, rect.h))
                headers.append(DockHeader(window: dock, rect: header))
                let content = LayoutRect(rect.x, header.bottom, rect.w, rect.h - header.h)
                place(dock, content, content)
                placeUserWindow(dock, content)
            }
            let sx = mainArea.map { main.w / Double($0.size.width) } ?? scale ?? 1
            let sy = mainArea.map { main.h / Double($0.size.height) } ?? scale ?? 1
            console =
                mainArea.flatMap(Self.textRect).flatMap {
                    LayoutRect(main.x + $0.x * sx, main.y + $0.y * sy, $0.w * sx, $0.h * sy).intersect(main)
                } ?? main
            for window in inArea {
                let g = window.geometry
                place(window, LayoutRect(main.x + Double(g.x) * sx, main.y + Double(g.y) * sy, Double(g.width) * sx, Double(g.height) * sy), main)
            }
            pane = main
            mainWindowSize = scale.map { Size(width: max(Int((main.w / $0).rounded()), 1), height: max(Int((main.h / $0).rounded()), 1)) }
        } else {
            if let mainArea, let text = Self.textRect(mainArea) {
                let areaW = Double(mainArea.size.width)
                let areaH = Double(mainArea.size.height)
                let topBorder = text.y
                let bottomBorder = max(0, areaH - text.bottom)
                var b = area.w / areaW
                if (topBorder + bottomBorder) * b > area.h * WindowLayoutLimits.maxBandsShare {
                    b = area.h * WindowLayoutLimits.maxBandsShare / (topBorder + bottomBorder)
                }
                let bandX = (area.w - areaW * b) / 2
                let topBand = LayoutRect(0, 0, area.w, topBorder * b)
                let stackedConsole = LayoutRect(0, topBand.bottom, area.w, area.h - topBand.h - bottomBorder * b)
                let bottomBand = LayoutRect(0, stackedConsole.bottom, area.w, bottomBorder * b)
                let t = area.w / text.w
                for window in inArea {
                    let g = window.geometry
                    let (x, y, w, h) = (Double(g.x), Double(g.y), Double(g.width), Double(g.height))
                    let cx = x + w / 2
                    let cy = y + h / 2
                    if cy < text.y {
                        place(window, LayoutRect(bandX + x * b, y * b, w * b, h * b), topBand)
                    } else if cy > text.bottom {
                        place(window, LayoutRect(bandX + x * b, bottomBand.y + (y - text.bottom) * b, w * b, h * b), bottomBand)
                    } else if cx < text.x || cx > text.right {
                        if WindowKind.consoles.contains(window.kind) || window.kind == WindowKind.mapper { pages.append(window) }
                    } else {
                        // Over the text: kept at the top or the bottom of the console, whichever it is nearer
                        let top =
                            cy < text.y + text.h / 2
                            ? stackedConsole.y + (y - text.y) * t : stackedConsole.bottom - (text.bottom - y) * t
                        place(window, LayoutRect((x - text.x) * t, top, w * t, h * t), stackedConsole)
                    }
                }
                console = stackedConsole
            } else {
                console = whole
                let s = scale ?? 1
                for window in inArea {
                    let g = window.geometry
                    place(window, LayoutRect(Double(g.x) * s, Double(g.y) * s, Double(g.width) * s, Double(g.height) * s), whole)
                }
            }
            pane = console
            pages += docks
            // The area as it would be in landscape, whichever way it is turned
            let long = max(area.w, area.h)
            let short = min(area.w, area.h)
            mainWindowSize = scale.map { Size(width: max(Int((long / $0).rounded()), 1), height: max(Int((short / $0).rounded()), 1)) }
        }

        // openMapWidget()'s map, a dock the main window's size, is a page in either layout
        pages += top.filter { $0.inDock && $0.kind == WindowKind.mapper && $0.shown }

        // A page's window fills the pane below its header
        let paneContent = LayoutRect(pane.x, pane.y + area.headerHeight, pane.w, max(0, pane.h - area.headerHeight))
        for page in pages where page.kind == WindowKind.userWindow { placeUserWindow(page, paneContent) }
        let tabHeaders = state.windows.compactMap { w in w.frameTabs.map { (w, $0) } }
        func headerShowing(_ page: ScriptWindowInfo) -> (ScriptWindowInfo, ScriptWindowInfo.FrameTabs)? {
            tabHeaders.first { page.kind == WindowKind.mxpFrame && $0.1.front == page.name }
        }
        let pages = pages
        // The page now in front of the tabs that key is a page of, should another of them have come in front of it
        func frontPageOfTabsHolding(_ key: WindowKey) -> ScriptWindowInfo? {
            guard key.kind == WindowKind.mxpFrame,
                let tabs = tabHeaders.first(where: { $0.1.pages.contains(key.name) })?.1, let front = tabs.front
            else { return nil }
            return pages.first { $0.key == WindowKey(front, WindowKind.mxpFrame) }
        }
        let selected = pages.first { $0.key == area.selectedPage } ?? area.selectedPage.flatMap(frontPageOfTabsHolding)

        // An MXP frame's tabs go above the page in front, as tall as Mudlet's scaled but never less than a header, and
        // no higher than the page may show
        let headerHeight = area.headerHeight
        // Clips read only once the pane's windows are placed: a tab strip in a page is held under what the page shows
        func tabsAbove(_ p: PlacedWindow, _ clips: [WindowKey: LayoutRect]) -> FrameTabStrip? {
            guard let (frame, tabs) = headerShowing(p.window) else { return nil }
            let height = Double(p.window.geometry.height)
            let h = max(headerHeight, height > 0 ? WindowLayoutLimits.frameTabsHeight * p.full.h / height : WindowLayoutLimits.frameTabsHeight)
            let top = clips[p.window.key]?.y ?? p.rect.y
            return FrameTabStrip(frame: frame, tabs: tabs, rect: LayoutRect(p.rect.x, max(p.full.y - h, top), p.rect.w, h))
        }

        var paneWindows: [PlacedWindow] = []
        var paneFrameTabs: [FrameTabStrip] = []
        if let selected, paneContent.h > 0 {
            var content = paneContent
            if let header = headerShowing(selected), paneContent.h > area.headerHeight {
                paneFrameTabs.append(
                    FrameTabStrip(frame: header.0, tabs: header.1, rect: LayoutRect(paneContent.x, paneContent.y, paneContent.w, area.headerHeight)))
                content = LayoutRect(paneContent.x, paneContent.y + area.headerHeight, paneContent.w, paneContent.h - area.headerHeight)
            }
            paneWindows.append(PlacedWindow(selected, rect: content, full: content, content: tree.scrollContent(selected, content)))
            var paneClips = self.clips
            tree.placeChildren(selected, content, content, &paneWindows, &paneClips)
            self.clips = paneClips
            paneFrameTabs += paneWindows.dropFirst().compactMap { tabsAbove($0, paneClips) }
        }

        let clips = clips
        return WindowLayout(
            fitted: area.fitted, scale: scale, mainWindowSize: mainWindowSize, console: console,
            main: area.fitted ? pane : whole, windows: placed, dockHeaders: headers, pages: pages,
            pane: selected != nil ? pane : nil,
            paneHeader: selected != nil ? LayoutRect(pane.x, pane.y, pane.w, max(min(area.headerHeight, pane.h), 0)) : nil,
            paneWindows: paneWindows, placements: placements,
            frameTabs: placed.compactMap { tabsAbove($0, clips) }, paneFrameTabs: paneFrameTabs, selectedPage: selected?.key)
    }

    private static func textRect(_ area: MainArea) -> LayoutRect? {
        let t = area.textRect
        return t.width > 0 && t.height > 0 ? LayoutRect(Double(t.x), Double(t.y), Double(t.width), Double(t.height)) : nil
    }
}

private enum WindowLayoutLimits {
    /// Docks take up to this share of the area's width (left and right) or height (top and bottom)
    static let dockShare = 0.25
    static let maxDocksPerAxis = 2
    // Stacked, the windows above and below the console take at most this share of the area's height
    static let maxBandsShare = 0.5
    // The height of an MXP frame's tab header in Mudlet's pixels, which its pages' geometry is below
    static let frameTabsHeight = 30.0
}

// The windows by parent, each parent's by stack order, without the consoles' own command lines, which go along their
// console's bottom
private struct Tree {
    private let byParent: [WindowKey?: [ScriptWindowInfo]]

    init(_ windows: [ScriptWindowInfo]) {
        let drawn = windows.filter { !($0.kind == WindowKind.commandLine && WindowKind.consoles.contains($0.parentKind)) }
        // A stable sort by stack order keeps the engine's order between equals
        byParent = Dictionary(grouping: drawn) { $0.parentKey }.mapValues { list in
            list.enumerated().sorted { ($0.element.stackOrder, $0.offset) < ($1.element.stackOrder, $1.offset) }.map(\.element)
        }
    }

    func children(_ parent: WindowKey?) -> [ScriptWindowInfo] { byParent[parent] ?? [] }

    /// Adds parent's shown children, and theirs, as drawn in rect and cut to clip, and what may show of each to clips;
    /// scrollBox is the box parent scrolls in. A scroll box's children are cut to its content instead
    func placeChildren(
        _ parent: ScriptWindowInfo, _ rect: LayoutRect, _ clip: LayoutRect, _ out: inout [PlacedWindow],
        _ clips: inout [WindowKey: LayoutRect], scrollBox: WindowKey? = nil
    ) {
        let sx = parent.geometry.width > 0 ? rect.w / Double(parent.geometry.width) : 1
        let sy = parent.geometry.height > 0 ? rect.h / Double(parent.geometry.height) : 1
        let content = scrollContent(parent, rect)
        let childClip = content ?? clip
        let box = content != nil ? parent.key : scrollBox
        for child in children(parent.key) where child.shown {
            let g = child.geometry
            let full = LayoutRect(rect.x + Double(g.x) * sx, rect.y + Double(g.y) * sy, Double(g.width) * sx, Double(g.height) * sy)
            guard let shown = full.intersect(childClip) else { continue }
            out.append(PlacedWindow(child, rect: shown, full: full, scrollBox: box, content: scrollContent(child, full)))
            clips[child.key] = childClip
            placeChildren(child, full, shown, &out, &clips, scrollBox: box)
        }
    }

    /// The area a scroll box drawn at rect scrolls its windows in, from the box's top left, or nil for a window that is
    /// not a scroll box. Mudlet's TScrollBox is a QScrollArea whose widget calls adjustSize() as a child moves,
    /// resizes, shows or hides: with no layout, that sizes it to the rectangle of the children not hidden and not of
    /// no size, grown by as much again as that rectangle's top left is from the widget's, which counts a child at a
    /// negative place but leaves it where no scroll reaches. One with no such child has the box's own area.
    func scrollContent(_ box: ScriptWindowInfo, _ rect: LayoutRect) -> LayoutRect? {
        guard box.kind == WindowKind.scrollBox else { return nil }
        let sx = box.geometry.width > 0 ? rect.w / Double(box.geometry.width) : 1
        let sy = box.geometry.height > 0 ? rect.h / Double(box.geometry.height) : 1
        let inside = children(box.key).filter { $0.visible && ($0.geometry.width != 0 || $0.geometry.height != 0) }.map(\.geometry)
        guard let left = inside.map(\.x).min(), let top = inside.map(\.y).min() else { return rect }
        // The rectangle's size and twice its top left: as far past its far edge as its near one is from the widget's
        let w = (inside.map { Int64($0.x) + Int64($0.width) }.max() ?? 0) + Int64(left)
        let h = (inside.map { Int64($0.y) + Int64($0.height) }.max() ?? 0) + Int64(top)
        return w < 0 || h < 0 ? rect : LayoutRect(rect.x, rect.y, Double(w) * sx, Double(h) * sy)
    }
}
