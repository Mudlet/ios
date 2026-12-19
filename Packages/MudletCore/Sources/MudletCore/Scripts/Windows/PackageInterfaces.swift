// Which packages' interfaces the app draws on a phone: Android's protocol PackageUi.kt (its docs/architecture.md,
// "Packages' interfaces on a phone"). A package declares that its interface fits a phone with mobile = [[yes]] in its
// config.lua, or setPackageInfo(name, "mobile", "yes"); the engine says which packages made each window and border.

/// Mudlet's starter UI, which stands in for a game's own interface
public let starterUI = "mudlet-base-ui"

extension ScriptWindows {
    /// The packages that made a window or a border the app leaves out unless the player shows them anyway
    public var undeclaredInterfaces: Set<String> {
        var names: Set<String> = []
        for window in windows where !window.mobile { names.formUnion(window.packages) }
        for look in mainArea?.looks ?? [] where !look.mobile { names.formUnion(look.packages) }
        return names
    }

    /// Whether the package manager offers the switch that shows a package's interface anyway: for a package that does
    /// not declare an interface fitting a phone, while a window or border of its is left out, or once the player shows
    /// it anyway, so that it can be undone
    public func offersShowAnyway(_ package: PackageInfo, shownAnyway: Set<String>) -> Bool {
        !package.mobile && (shownAnyway.contains(package.name) || undeclaredInterfaces.contains(package.name))
    }

    /// What of these the app draws: a package whose details do not declare an interface that fits a phone has its
    /// windows and borders left out, unless the player shows it anyway, by name in shownAnyway. A mapper, and each
    /// window that holds a mapper or a window drawn for a package of its own, stays. A window left out takes the
    /// windows in it with it. A border left out gives its strip to the console, unless a window drawn lies in it. Once
    /// the player shows such a package anyway, the starter UI's windows and borders are left out, map and all, as on
    /// the desktop, where it stands aside for a game's own interface. On a large window every package's interface is
    /// drawn, as on the desktop, and the starter UI stands aside for them.
    ///
    /// The engine is told nothing of this: scripts see every window, laid out as though all were drawn.
    public func drawn(shownAnyway: Set<String>, largeWindow: Bool = false) -> ScriptWindows {
        let undeclared = undeclaredInterfaces
        let shown = largeWindow ? shownAnyway.union(undeclared) : shownAnyway
        let starterAside = !undeclared.isDisjoint(with: shown)
        let hidden = hiddenWindows(shown, starterAside: starterAside)
        var drawn = self
        if !hidden.isEmpty { drawn.windows = windows.filter { !hidden.contains($0.key) } }
        drawn.mainArea = mainArea.map { borderless($0, kept: drawn.windows, shown: shown, starterAside: starterAside) }
        return drawn
    }

    private func hiddenWindows(_ shown: Set<String>, starterAside: Bool) -> Set<WindowKey> {
        func aside(_ window: ScriptWindowInfo) -> Bool { starterAside && starterUIOwn(window.packages) }
        guard windows.contains(where: { hiddenOwn($0.packages, $0.mobile, shown) || aside($0) }) else { return [] }
        let byKey = Dictionary(windows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        func parent(_ window: ScriptWindowInfo) -> ScriptWindowInfo? { window.parentKey.flatMap { byKey[$0] } }

        // A mapper stays and keeps what holds it, as does a window drawn for its own package; the starter UI's, standing
        // aside, go all the same
        var holders: Set<WindowKey> = []
        for window in windows {
            let anchor =
                window.kind == WindowKind.mapper
                || (!window.packages.isEmpty && !hiddenOwn(window.packages, window.mobile, shown) && !aside(window))
            guard anchor else { continue }
            var at = parent(window)
            while let holder = at, holders.insert(holder.key).inserted { at = parent(holder) }
        }
        // Parents come before the windows they hold
        var hidden: Set<WindowKey> = []
        for window in windows {
            let kept = window.kind == WindowKind.mapper || holders.contains(window.key)
            let own = (hiddenOwn(window.packages, window.mobile, shown) && !kept) || aside(window)
            if own || parent(window).map({ hidden.contains($0.key) }) == true { hidden.insert(window.key) }
        }
        return hidden
    }

    // The main area with the text rectangle grown over each border left out: to the area's edge, or to the nearest
    // window drawn in that border's strip
    private func borderless(_ area: MainArea, kept: [ScriptWindowInfo], shown: Set<String>, starterAside: Bool) -> MainArea {
        let borders: Set<String> = ["borderTop", "borderRight", "borderBottom", "borderLeft"]
        let hiddenBorders = Set(
            area.looks.filter {
                borders.contains($0.look)
                    && (hiddenOwn($0.packages, $0.mobile, shown) || (starterAside && starterUIOwn($0.packages)))
            }.map(\.look))
        let text = area.textRect
        guard !hiddenBorders.isEmpty, text.width > 0, text.height > 0 else { return area }
        let inArea = kept.filter {
            $0.parentKey == nil && !$0.inDock && $0.shown && $0.geometry.width > 0 && $0.geometry.height > 0
        }.map(\.geometry)
        var left = text.x
        var top = text.y
        var right = text.x + text.width
        var bottom = text.y + text.height
        if hiddenBorders.contains("borderTop") {
            top = inArea.filter { $0.y + $0.height / 2 < text.y }.map { $0.y + $0.height }.max().map { min(max($0, 0), top) } ?? 0
        }
        if hiddenBorders.contains("borderBottom") {
            bottom =
                inArea.filter { $0.y + $0.height / 2 > text.y + text.height }.map(\.y).min().map { max($0, bottom) }
                ?? max(area.size.height, bottom)
        }
        if hiddenBorders.contains("borderLeft") {
            left = inArea.filter { $0.x + $0.width / 2 < text.x }.map { $0.x + $0.width }.max().map { min(max($0, 0), left) } ?? 0
        }
        if hiddenBorders.contains("borderRight") {
            right =
                inArea.filter { $0.x + $0.width / 2 > text.x + text.width }.map(\.x).min().map { max($0, right) }
                ?? max(area.size.width, right)
        }
        var grown = area
        grown.textRect = Rect(x: left, y: top, width: right - left, height: bottom - top)
        return grown
    }
}

// Only what packages made: the package manager offers no switch for anything else
private func hiddenOwn(_ packages: [String], _ mobile: Bool, _ shown: Set<String>) -> Bool {
    !mobile && !packages.isEmpty && packages.allSatisfy { !shown.contains($0) }
}

private func starterUIOwn(_ packages: [String]) -> Bool {
    !packages.isEmpty && packages.allSatisfy { $0 == starterUI }
}

/// Whether Mudlet reads a main window of size, at pixelScale of its pixels to the point, as compact in width or
/// height (TMainWindowInfo's size classes, which scripts read with getMainWindowInfo()): where the starter UI lays
/// itself out for a phone, and the app leaves out the interfaces made for larger screens
public func compactMainWindow(_ size: Size, pixelScale: Double) -> Bool {
    Double(size.width) / pixelScale < 600 || Double(size.height) / pixelScale < 480
}
