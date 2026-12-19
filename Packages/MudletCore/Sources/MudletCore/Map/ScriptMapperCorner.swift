/// A script's mapper window drawn in a corner of the game area with its panel beside it, as Android's ScriptWindowsArea
/// draws it: the window, by key, and where MapCorner.of puts it and its panel
public struct ScriptMapperCorner: Sendable, Hashable {
    public var key: WindowKey
    public var corner: MapCorner

    public init(key: WindowKey, corner: MapCorner) {
        self.key = key
        self.corner = corner
    }
}

extension WindowLayout {
    /// The game area a script's mapper window's corner is in (mapperCorner(in:)), for one width by height points: all
    /// of it but the window switcher's row, switcher points high along its bottom, while there are pages for it
    public func mapperArea(width: Double, height: Double, switcher: Double) -> LayoutRect {
        LayoutRect(0, 0, width, pages.isEmpty ? height : max(height - switcher, 0))
    }

    /// Where the script's mapper window drawn outside the pane goes in area, the game area less the window switcher's
    /// row while it shows, in points, or nil for none: none drawn, one in a scroll box, which scrolls with it, or one
    /// with no corner (MapCorner.of). The map stops short of the other windows outside scroll boxes, the docks' title
    /// rows and the MXP frames' tab headers, which are drawn over the area as well
    public func mapperCorner(in area: LayoutRect) -> ScriptMapperCorner? {
        guard let mapper = windows.first(where: { $0.window.kind == WindowKind.mapper && $0.scrollBox == nil }) else {
            return nil
        }
        func px(_ rect: LayoutRect) -> PxRect { PxRect(rect.x, rect.y, rect.w, rect.h) }
        let others =
            windows.filter { $0.scrollBox == nil && $0.window.key != mapper.window.key }.map(\.rect)
            + dockHeaders.map(\.rect) + frameTabs.map(\.rect)
        guard let corner = MapCorner.of(window: px(mapper.rect), area: px(area), others: others.map(px), scale: 1) else {
            return nil
        }
        return ScriptMapperCorner(key: mapper.window.key, corner: corner)
    }

    /// The windows to draw outside the pane (DrawnWindow.of), the mapper corner names after the rest, so that the map
    /// and its panel go over the windows it grew among
    public func drawn(mapperCorner: ScriptMapperCorner?) -> [DrawnWindow] {
        let all = DrawnWindow.of(windows)
        guard let key = mapperCorner?.key else { return all }
        return all.filter { $0.placed.window.key != key } + all.filter { $0.placed.window.key == key }
    }
}
