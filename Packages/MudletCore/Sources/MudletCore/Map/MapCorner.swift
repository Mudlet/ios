import Foundation

/// Where a script's mapper window is drawn when there is room beside it for its buttons: its map, grown when small for
/// the game area, its shape kept, from the corner of it nearest the area's corner, and its buttons, area and level and
/// map info in panel beside it, under it when below and over it otherwise, against its right edge when right and its
/// left otherwise. The map and the panel never overlap, and both are inside the area. Made by of().
public struct MapCorner: Sendable, Hashable {
    public var map: PxRect
    public var panel: PxRect
    public var below: Bool
    public var right: Bool

    /// A small map grows to this share of the game area's width and height, within minSide and maxSide points
    public static let fraction = 0.4
    public static let minSide = 120.0
    public static let maxSide = 320.0

    /// A row of 44 point buttons with 4 round it, and 4 more as Android's 48 dp ones have: the least of the panel's
    /// height, the same on both
    public static let row = 56.0

    /// The least of the panel's width: three of those buttons with room round them, about a phone's map's width
    public static let panelWidth = 152.0

    // Steps of the search for how far the map grows before it reaches another window
    static let searchSteps = 24

    /// The least rect that holds the map and the panel
    public var bounds: PxRect {
        let x = min(map.x, panel.x)
        let y = min(map.y, panel.y)
        return PxRect(x, y, max(map.right, panel.right) - x, max(map.bottom, panel.bottom) - y)
    }

    public init(map: PxRect, panel: PxRect, below: Bool, right: Bool) {
        self.map = map
        self.panel = panel
        self.below = below
        self.right = right
    }

    /// Where the mapper window shown at window is drawn in the game area area, in pixels of scale to the point, or nil
    /// for one drawn where it is with its panel inside it: one with no room under or over it for a row of the panel,
    /// or as large as a map grows whose panel would cover any of others, the other things drawn over the area, that
    /// the window does not. A small one grows over the console's text but stops short of any of others it did not
    /// already overlap, and its panel goes beside it whatever it covers, as the map is too small to share its room. The
    /// panel is at most as high as the map, so that the two leave the text below or above them in sight, and scrolls.
    public static func of(window: PxRect, area: PxRect, others: [PxRect], scale: Double) -> MapCorner? {
        if window.w <= 0 || window.h <= 0 || area.w <= 0 || area.h <= 0 { return nil }
        let row = Self.row * scale
        let right = window.x + window.w / 2 > area.x + area.w / 2
        let below = window.y + window.h / 2 <= area.y + area.h / 2
        let boxW = min(max(area.w * fraction, minSide * scale), maxSide * scale)
        let boxH = min(max(area.h * fraction, minSide * scale), maxSide * scale)
        let roomW = right ? window.right - area.x : area.right - window.x
        let roomH = (below ? area.bottom - window.y : window.bottom - area.y) - row
        if roomH < window.h { return nil }
        let most = min(boxW / window.w, boxH / window.h, roomW / window.w, roomH / window.h)

        func grown(_ g: Double) -> PxRect {
            let w = window.w * g
            let h = window.h * g
            return PxRect(right ? window.right - w : window.x, below ? window.y : window.bottom - h, w, h)
        }
        var g = max(most, 1)
        for other in others {
            if other.intersect(window) != nil || other.intersect(grown(g)) == nil { continue }
            var clear = 1.0
            var hits = g
            for _ in 0..<searchSteps {
                let mid = (clear + hits) / 2
                if other.intersect(grown(mid)) == nil { clear = mid } else { hits = mid }
            }
            g = clear
        }
        let map = grown(g)
        let panelW = min(max(map.w, panelWidth * scale), area.w)
        let panelX = right ? max(area.x, map.right - panelW) : min(map.x, area.right - panelW)
        let panel: PxRect
        if below {
            panel = PxRect(panelX, map.bottom, panelW, min(area.bottom - map.bottom, max(map.h, row)))
        } else {
            let top = max(area.y, map.y - max(map.h, row))
            panel = PxRect(panelX, top, panelW, map.y - top)
        }
        if most <= 1 && others.contains(where: { $0.intersect(window) == nil && $0.intersect(panel) != nil }) { return nil }
        return MapCorner(map: map, panel: panel, below: below, right: right)
    }

    /// Where the app's own map goes in the console area, in pixels of scale to the point, or nil where it has no room:
    /// as of() places a square mapper window minSide a side at the area's top right, so it grows as a script's small
    /// mapper does, over the console's text but short of any of others, and its panel goes under it. None where that
    /// square would cover any of others: a script's mapper is its own window, but this map would hide the script's. A
    /// right-to-left language mirrors the area, as it mirrors the windows.
    public static func ofAppMap(area: PxRect, others: [PxRect], scale: Double) -> MapCorner? {
        let side = minSide * scale
        let seed = PxRect(area.right - side, area.y, side, side)
        if area.w < side || others.contains(where: { $0.intersect(seed) != nil }) { return nil }
        return of(window: seed, area: area, others: others, scale: scale)
    }
}
