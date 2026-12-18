/// What of the profile's script windows the app draws, of those packages made: a package whose details do not declare
/// an interface that fits a phone (ScriptWindowInfo.mobile, MainArea.Look.mobile) has its windows and its borders left
/// out, unless the player shows them anyway, by the package's name in shownAnyway. A mapper, and each window that holds
/// a mapper or a window drawn for a package of its own, stays. A window left out takes the windows in it with it. A
/// border left out gives its strip to the console, unless a window drawn lies in it. Once the player shows such a
/// package anyway, the starter UI's windows and borders are left out, map and all, as on the desktop, where it stands
/// aside for a game's own interface. On a largeWindow every package's interface is drawn, as on the desktop, and the
/// starter UI stands aside for them.
///
/// The engine is told nothing of this: what scripts see comes from the windows as they are, for which the app lays out
/// what Mudlet is told, as though every window were drawn.
public enum PackageUi {
    /// Mudlet's starter UI, which stands in for a game's own interface
    public static let starterUi = "mudlet-base-ui"

    private static let compactBelowWidthDp = 600.0
    private static let compactBelowHeightDp = 480.0

    private static let borders: Set<String> = ["borderTop", "borderRight", "borderBottom", "borderLeft"]

    /// The windows, in the engine's order, and the main area drawn; the same ones when nothing is left out
    public static func drawn(
        _ windows: [ScriptWindowInfo], mainArea: MainArea?, shownAnyway: Set<String>, largeWindow: Bool = false
    ) -> (windows: [ScriptWindowInfo], mainArea: MainArea?) {
        let undeclared = undeclaredUi(windows, mainArea: mainArea)
        let shown = largeWindow ? shownAnyway.union(undeclared) : shownAnyway
        let starterUiAside = undeclared.contains { shown.contains($0) }
        let hidden = hiddenWindows(windows, shown, starterUiAside)
        let kept = hidden.isEmpty ? windows : windows.filter { !hidden.contains(Key($0)) }
        return (kept, mainArea.map { borderless($0, kept, shown, starterUiAside) })
    }

    /// Whether Mudlet reads a main window of size, at pixelScale of its pixels to the dp, as compact in width or height
    /// (`TMainWindowInfo`'s size classes, which scripts read with `getMainWindowInfo()`): where the starter UI lays
    /// itself out for a phone, and the app leaves out the interfaces made for larger screens
    public static func compactMainWindow(_ size: Size, pixelScale: Double) -> Bool {
        Double(size.width) / pixelScale < compactBelowWidthDp || Double(size.height) / pixelScale < compactBelowHeightDp
    }

    /// The packages that made a window or a border the app leaves out unless the player shows them anyway
    public static func undeclaredUi(_ windows: [ScriptWindowInfo], mainArea: MainArea?) -> Set<String> {
        var out = Set<String>()
        for window in windows where !window.mobile { out.formUnion(window.packages) }
        for look in mainArea?.looks ?? [] where !look.mobile { out.formUnion(look.packages) }
        return out
    }

    /// A script window is known by its name and kind, as a console's own command line has its console's name
    private struct Key: Hashable {
        let name: String
        let kind: String

        init(name: String, kind: String) {
            self.name = name
            self.kind = kind
        }

        init(_ window: ScriptWindowInfo) {
            self.init(name: window.name, kind: window.kind)
        }
    }

    // Only what packages made: the package manager offers no switch for anything else
    private static func hiddenOwn(_ packages: [String], _ mobile: Bool, _ shownAnyway: Set<String>) -> Bool {
        !mobile && !packages.isEmpty && !packages.contains { shownAnyway.contains($0) }
    }

    private static func starterUiOwn(_ packages: [String]) -> Bool {
        !packages.isEmpty && packages.allSatisfy { $0 == starterUi }
    }

    private static func hiddenWindows(_ windows: [ScriptWindowInfo], _ shownAnyway: Set<String>, _ starterUiAside: Bool) -> Set<Key> {
        func aside(_ window: ScriptWindowInfo) -> Bool { starterUiAside && starterUiOwn(window.packages) }
        if !windows.contains(where: { hiddenOwn($0.packages, $0.mobile, shownAnyway) || aside($0) }) { return [] }
        let byKey = Dictionary(windows.map { (Key($0), $0) }, uniquingKeysWith: { _, last in last })
        func parentOf(_ window: ScriptWindowInfo) -> ScriptWindowInfo? {
            window.parentKind.isEmpty ? nil : byKey[Key(name: window.parent, kind: window.parentKind)]
        }

        // A mapper, and a window drawn for its own package, keep what holds them, but for the starter UI standing aside
        var holders = Set<Key>()
        for window in windows {
            let anchor = window.kind == "mapper"
                || (!window.packages.isEmpty && !hiddenOwn(window.packages, window.mobile, shownAnyway) && !aside(window))
            if !anchor { continue }
            var parent = parentOf(window)
            while let p = parent, holders.insert(Key(p)).inserted { parent = parentOf(p) }
        }
        // Parents come before the windows they hold
        var hidden = Set<Key>()
        for window in windows {
            let parent = parentOf(window)
            let own = (hiddenOwn(window.packages, window.mobile, shownAnyway) && !holders.contains(Key(window))) || aside(window)
            if own || parent.map({ hidden.contains(Key($0)) }) == true { hidden.insert(Key(window)) }
        }
        return hidden
    }

    // The main area with the text rectangle grown over each border left out: to the area's edge, or to the nearest
    // window drawn in that border's strip
    private static func borderless(_ area: MainArea, _ kept: [ScriptWindowInfo], _ shownAnyway: Set<String>, _ starterUiAside: Bool) -> MainArea {
        let hiddenBorders = Set(
            area.looks
                .filter { borders.contains($0.look) && (hiddenOwn($0.packages, $0.mobile, shownAnyway) || (starterUiAside && starterUiOwn($0.packages))) }
                .map(\.look)
        )
        let text = area.textRect
        if hiddenBorders.isEmpty || text.width <= 0 || text.height <= 0 { return area }
        let inArea = kept
            .filter { $0.parentKind.isEmpty && !$0.inDock && $0.shown && $0.geometry.width > 0 && $0.geometry.height > 0 }
            .map(\.geometry)
        var left = text.x
        var top = text.y
        var right = text.x + text.width
        var bottom = text.y + text.height
        if hiddenBorders.contains("borderTop") {
            top = inArea.filter { $0.y + $0.height / 2 < text.y }.map { $0.y + $0.height }.max().map { min(max($0, 0), top) } ?? 0
        }
        if hiddenBorders.contains("borderBottom") {
            bottom = inArea.filter { $0.y + $0.height / 2 > text.y + text.height }.map(\.y).min().map { max($0, bottom) }
                ?? max(area.size.height, bottom)
        }
        if hiddenBorders.contains("borderLeft") {
            left = inArea.filter { $0.x + $0.width / 2 < text.x }.map { $0.x + $0.width }.max().map { min(max($0, 0), left) } ?? 0
        }
        if hiddenBorders.contains("borderRight") {
            right = inArea.filter { $0.x + $0.width / 2 > text.x + text.width }.map(\.x).min().map { max($0, right) }
                ?? max(area.size.width, right)
        }
        var out = area
        out.textRect = Rect(x: left, y: top, width: right - left, height: bottom - top)
        return out
    }
}
