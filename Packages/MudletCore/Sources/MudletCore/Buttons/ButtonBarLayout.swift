/// The side of the game area the app draws a ButtonBar on: a row above or below it, or a strip at its start or end
public enum BarSide: Sendable, Hashable {
    case top, bottom, start, end
}

/// A button of a bar in its grid, from the top left: row and column from 0
public struct BarCell: Sendable, Hashable {
    public var button: BarButton
    public var row: Int
    public var column: Int

    public init(button: BarButton, row: Int, column: Int) {
        self.button = button
        self.row = row
        self.column = column
    }
}

/// A bar as the game screen draws it: on side, its buttons in a grid of rows by columns, laid out as upstream's bar
/// lays them out, horizontal or not
public struct PlacedBar: Sendable, Hashable {
    public var bar: ButtonBar
    public var side: BarSide
    public var horizontal: Bool
    public var rows: Int
    public var columns: Int
    public var cells: [BarCell]

    public init(bar: ButtonBar, side: BarSide, horizontal: Bool, rows: Int, columns: Int, cells: [BarCell]) {
        self.bar = bar
        self.side = side
        self.horizontal = horizontal
        self.rows = rows
        self.columns = columns
        self.cells = cells
    }
}

/// Where the game screen draws the profile's button bars, and how it lays out each one's buttons
public enum ButtonBarLayout {
    /// Each of bars as the game screen draws it, in their order. A top bar is a row above the game area. With the
    /// area fitted, a left or right bar is a strip at that side, as Mudlet's are beside its main console, and a
    /// floating bar, which the GUI lets the player dock, is a row below the area, or a strip at its end when vertical.
    /// In a narrower area there is no room for strips: a left bar is a row above, and a right or floating bar one
    /// below. A bar whose ButtonBar.place is none of upstream's four is left out, as Android leaves it out.
    public static func of(_ bars: [ButtonBar], fitted: Bool) -> [PlacedBar] {
        bars.compactMap { bar in
            let side: BarSide
            // A bar where Mudlet puts it keeps its orientation; one moved to a row or strip takes that row's or strip's
            let moved: Bool
            switch bar.place {
            case "top":
                side = .top
                moved = false
            case "left":
                side = fitted ? .start : .top
                moved = side != .start
            case "right":
                side = fitted ? .end : .bottom
                moved = side != .end
            case "floating":
                side = fitted && bar.vertical ? .end : .bottom
                moved = true
            default:
                return nil
            }
            let horizontal = moved ? side == .top || side == .bottom : !bar.vertical
            return place(bar, side: side, horizontal: horizontal)
        }
    }

    /// bar's buttons in its grid, as TEasyButtonBar places them: the first ButtonBar.fillerOffset places left empty,
    /// then a horizontal bar fills each column top to bottom with ButtonBar.columns buttons and then the next column
    /// to its right, and a vertical one each row left to right with that many and then the next row below
    public static func place(_ bar: ButtonBar, side: BarSide, horizontal: Bool) -> PlacedBar {
        let lines = max(bar.columns, 1)
        let filler = max(bar.fillerOffset, 0)
        let cells = bar.buttons.enumerated().map { i, button in
            let place = filler + i
            return horizontal
                ? BarCell(button: button, row: place % lines, column: place / lines)
                : BarCell(button: button, row: place / lines, column: place % lines)
        }
        let rows = (cells.map(\.row).max() ?? -1) + 1
        let columns = (cells.map(\.column).max() ?? -1) + 1
        return PlacedBar(bar: bar, side: side, horizontal: horizontal, rows: rows, columns: columns, cells: cells)
    }

    /// The entries of the menu the folder button opens. A floating bar's folder holds one entry, the folder itself,
    /// whose entries are all of the folder's buttons, as the GUI's toolbar menu does; the app shows those at once.
    public static func menuOf(_ button: BarButton) -> [BarButton] {
        if button.children.count == 1, let only = button.children.first, only.id == button.id, only.menu {
            return only.children
        }
        return button.children
    }
}

/// An entry of the menu of the commands packages added: a command, or a submenu named by a part of its menu path
public enum CommandEntry: Sendable, Hashable {
    case command(AddonCommandInfo)
    case submenu(name: String, entries: [CommandEntry])
}

/// The menu the game screen lists the profile's AddonCommandInfos in
public enum CommandMenu {
    /// The commands of commands the GUI shows, those on its menu or its toolbar, in the order they were added: one on
    /// the menu in the submenus its menuPath names, each where its first command is; one only on the toolbar in the
    /// menu itself. A disabled one is listed, to be shown disabled.
    public static func of(_ commands: [AddonCommandInfo]) -> [CommandEntry] {
        entries(commands.filter { $0.onMenu || $0.onToolbar }.map { command in
            let path = command.onMenu
                ? command.menuPath.unicodeScalars.split(separator: "/", omittingEmptySubsequences: false)
                    .map { trim(String(String.UnicodeScalarView($0))) }
                    .filter { !$0.isEmpty }
                : []
            return (path, command)
        })
    }

    // The entries of a menu holding items, each with its path below that menu. Names are told apart by their UTF-16
    // units, as Android's are: Swift's == takes canonically equivalent names, such as an é composed or not, as one.
    private static func entries(_ items: [([String], AddonCommandInfo)]) -> [CommandEntry] {
        var submenus = Set<[UInt16]>()
        return items.compactMap { path, command in
            guard let name = path.first else { return .command(command) }
            let units = Array(name.utf16)
            if !submenus.insert(units).inserted { return nil }
            let below = items.filter { $0.0.first.map { Array($0.utf16) == units } ?? false }.map { (Array($0.0.dropFirst()), $0.1) }
            return .submenu(name: name, entries: entries(below))
        }
    }

    // Kotlin's String.trim(), which takes off what Char.isWhitespace() calls white space: Unicode's space separators,
    // line and paragraph separators, and the controls \t to \r and \u{1C} to \u{1F}
    private static func trim(_ text: String) -> String {
        func isWhitespace(_ c: Unicode.Scalar) -> Bool {
            switch c.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
            default: return (0x09...0x0D).contains(c.value) || (0x1C...0x1F).contains(c.value)
            }
        }
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { !isWhitespace($0) }),
              let last = scalars.lastIndex(where: { !isWhitespace($0) }) else { return "" }
        return String(scalars[first...last])
    }
}
