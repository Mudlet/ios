import Testing
@testable import MudletCore

/// Where the game screen draws button bars, how it lays out their buttons, and the commands' menu
struct ButtonBarLayoutTests {
    private struct Cell: Hashable {
        let id: Int
        let row: Int
        let column: Int

        init(_ id: Int, _ row: Int, _ column: Int) {
            self.id = id
            self.row = row
            self.column = column
        }
    }

    private static let places = ["top", "left", "right", "floating"]

    private func button(_ id: Int, menu: Bool = false, children: [BarButton] = []) -> BarButton {
        BarButton(id: id, name: "b\(id)", menu: menu, children: children)
    }

    private func bar(_ place: String, vertical: Bool = false, columns: Int = 1, fillerOffset: Int = 0, buttons: Int = 3) -> ButtonBar {
        ButtonBar(
            id: Self.places.firstIndex(of: place) ?? -1, name: place, place: place, vertical: vertical, columns: columns,
            fillerOffset: fillerOffset, buttons: (0..<buttons).map { button($0 + 1) }
        )
    }

    private func command(_ id: Int, _ menuPath: String = "", onMenu: Bool = true, onToolbar: Bool = false) -> AddonCommandInfo {
        AddonCommandInfo(id: id, name: "c\(id)", menuPath: menuPath, onMenu: onMenu, onToolbar: onToolbar)
    }

    private func cells(_ placed: PlacedBar) -> [Cell] {
        placed.cells.map { Cell($0.button.id, $0.row, $0.column) }
    }

    @Test func fittedBarsGoWhereMudletPutsThem() {
        let bars = [bar("top"), bar("left", vertical: true), bar("right", vertical: true), bar("floating")]
        #expect(ButtonBarLayout.of(bars, fitted: true).map(\.side) == [.top, .start, .end, .bottom])
        // A vertical floating bar is a strip at the end
        #expect(ButtonBarLayout.of([bar("floating", vertical: true)], fitted: true).map(\.side) == [.end])
        // Each keeps its own orientation, a floating one its strip's or row's
        #expect(ButtonBarLayout.of(bars, fitted: true).map(\.horizontal) == [true, false, false, true])
        #expect(ButtonBarLayout.of([bar("left", vertical: false)], fitted: true).map(\.horizontal) == [true])
    }

    @Test func aNarrowAreaHasRowsAboveAndBelowAndTheMovedBarsLieAlongThem() {
        let bars = [bar("top", vertical: true), bar("left", vertical: true), bar("right", vertical: true), bar("floating", vertical: true)]
        let placed = ButtonBarLayout.of(bars, fitted: false)
        #expect(placed.map(\.side) == [.top, .top, .bottom, .bottom])
        // The top bar is where Mudlet puts it, so it stays vertical; the others lie along their rows
        #expect(placed.map(\.horizontal) == [false, true, true, true])
        #expect(cells(placed[1]) == [Cell(1, 0, 0), Cell(2, 0, 1), Cell(3, 0, 2)])
    }

    @Test func aBarInAPlaceUpstreamDoesNotNameIsLeftOut() {
        #expect(ButtonBarLayout.of([bar("bottom"), bar("top")], fitted: true).map(\.bar.name) == ["top"])
    }

    @Test func aHorizontalBarFillsColumnsTopToBottomAfterItsFiller() {
        // Two buttons to a column, the first place empty
        let placed = ButtonBarLayout.place(bar("top", columns: 2, fillerOffset: 1, buttons: 4), side: .top, horizontal: true)
        #expect(cells(placed) == [Cell(1, 1, 0), Cell(2, 0, 1), Cell(3, 1, 1), Cell(4, 0, 2)])
        #expect(placed.rows == 2)
        #expect(placed.columns == 3)
    }

    @Test func aVerticalBarFillsRowsLeftToRight() {
        let placed = ButtonBarLayout.place(bar("left", vertical: true, columns: 3, fillerOffset: 2, buttons: 3), side: .start, horizontal: false)
        #expect(cells(placed) == [Cell(1, 0, 2), Cell(2, 1, 0), Cell(3, 1, 1)])
        #expect(placed.rows == 2)
        #expect(placed.columns == 3)
        // No buttons, no grid; a nonsensical column count is one
        let empty = ButtonBarLayout.place(bar("top", buttons: 0), side: .top, horizontal: true)
        #expect(empty.rows == 0 && empty.columns == 0)
        #expect(cells(ButtonBarLayout.place(bar("top", columns: 0, buttons: 2), side: .top, horizontal: true)) == [Cell(1, 0, 0), Cell(2, 0, 1)])
    }

    @Test func aFloatingBarsFolderShowsItsButtonsAtOnce() {
        let entries = [button(5), button(6)]
        // On a docked bar the folder's menu is its buttons
        #expect(ButtonBarLayout.menuOf(button(4, menu: true, children: entries)) == entries)
        // On a floating bar it holds the folder itself, whose menu is its buttons
        #expect(ButtonBarLayout.menuOf(button(4, menu: true, children: [button(4, menu: true, children: entries)])) == entries)
        // A folder holding one other folder keeps it
        let inner = button(7, menu: true, children: entries)
        #expect(ButtonBarLayout.menuOf(button(4, menu: true, children: [inner])) == [inner])
    }

    @Test func commandsAreNestedByTheirMenuPathsInTheOrderTheyCame() {
        let a = command(1, "Tools/Voices")
        let b = command(2, onMenu: false, onToolbar: true)
        let c = command(3, "Tools")
        let d = command(4, " Tools / Voices ")
        // Neither on the menu nor on the toolbar: the GUI does not show it
        let e = command(5, onMenu: false)
        // On the menu with no submenu: in the menu itself
        let f = command(6, "")
        #expect(
            CommandMenu.of([a, b, c, d, e, f]) == [
                .submenu(name: "Tools", entries: [.submenu(name: "Voices", entries: [.command(a), .command(d)]), .command(c)]),
                .command(b),
                .command(f),
            ]
        )
    }

    @Test func menuPathsAreSplitAndTrimmedAsKotlinDoes() {
        // A no-break space and an ideographic one are white space to Kotlin's trim(); a slash before a combining mark
        // still splits; names equal only once normalized are two submenus
        let composed = command(1, "\u{00A0}Caf\u{00E9}\u{3000}/x")
        let decomposed = command(2, "Cafe\u{0301}/\u{0301}y")
        #expect(
            CommandMenu.of([composed, decomposed]) == [
                .submenu(name: "Caf\u{00E9}", entries: [.submenu(name: "x", entries: [.command(composed)])]),
                .submenu(name: "Cafe\u{0301}", entries: [.submenu(name: "\u{0301}y", entries: [.command(decomposed)])]),
            ]
        )
    }
}
