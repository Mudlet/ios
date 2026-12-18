import Testing
@testable import MudletCore

/// A window for these tests and WindowLayoutTests: a shown mini console in the main window's area, unless told
func scriptWindow(
    _ name: String,
    _ kind: String = WindowKind.miniConsole,
    x: Int = 0,
    y: Int = 0,
    w: Int = 100,
    h: Int = 100,
    parent: String = "",
    parentKind: String = "",
    shown: Bool = true,
    stack: Int = 0,
    dock: ScriptWindowInfo.Dock? = nil,
    inDock: Bool? = nil,
    frameTabs: ScriptWindowInfo.FrameTabs? = nil
) -> ScriptWindowInfo {
    ScriptWindowInfo(
        name: name,
        kind: kind,
        parent: parent,
        parentKind: parentKind,
        geometry: Rect(x: x, y: y, width: w, height: h),
        visible: shown,
        shown: shown,
        stackOrder: stack,
        inDock: inDock ?? (dock != nil),
        dock: dock,
        console: ScriptWindows.consoleKinds.contains(kind) ? ScriptWindowInfo.Console(columns: 80, rows: 20) : nil,
        frameTabs: frameTabs
    )
}

/// rows as a console's text, each without runs
func windowRows(_ rows: String...) -> WindowText {
    WindowText(lineCount: rows.count, first: 0, rows: rows.map { WindowText.Row(text: $0) })
}

func mudletArea(_ w: Int, _ h: Int, columns: Int, rows: Int, textX: Int, textY: Int, textW: Int, textH: Int) -> MainArea {
    MainArea(size: Size(width: w, height: h), grid: Size(width: columns, height: rows), textRect: Rect(x: textX, y: textY, width: textW, height: textH))
}

/// How the script windows' state follows what the engine tells the app's IFrontend
struct ScriptWindowsTests {
    private func listed(_ windows: ScriptWindowInfo..., labels: [LabelInfo] = [], textBoxes: [TextBoxInfo] = []) -> ScriptWindows {
        ScriptWindows().afterWindows(windows, labels: labels, textBoxes: textBoxes)
    }

    private func listed(after state: ScriptWindows, _ windows: ScriptWindowInfo..., labels: [LabelInfo] = [], textBoxes: [TextBoxInfo] = []) -> ScriptWindows {
        state.afterWindows(windows, labels: labels, textBoxes: textBoxes)
    }

    @Test func aWindowIsKnownByItsNameAndKind() {
        let line = scriptWindow("chat", WindowKind.commandLine, parent: "chat", parentKind: WindowKind.miniConsole)
        let state = listed(scriptWindow("chat"), line)
        #expect(state.windows.count == 2)
        #expect(state.commandLineOf(state.windows[0]) == line)
        var hiddenLine = line
        hiddenLine.shown = false
        let hidden = listed(after: state, scriptWindow("chat"), hiddenLine)
        #expect(hidden.commandLineOf(hidden.windows[0]) == nil)
        let gone = listed(after: state, scriptWindow("chat"))
        #expect(gone.windows.map(\.kind) == [WindowKind.miniConsole])
        #expect(gone.commandLineOf(gone.windows[0]) == nil)
        // A label of the console's name holds no command line
        #expect(state.commandLineOf(scriptWindow("chat", WindowKind.label)) == nil)
    }

    @Test func anMxpFramesPageIsTitledAsItsTab() {
        let tabs = ScriptWindowInfo.FrameTabs(pages: ["tabs", "chat"], titles: ["Tabs", "Chat"], current: 1)
        let header = scriptWindow("tabs", WindowKind.mxpFrame, frameTabs: tabs)
        let chat = scriptWindow("chat", WindowKind.mxpFrame)
        let state = listed(header, chat, scriptWindow("side", WindowKind.mxpFrame), scriptWindow("chat"))
        #expect(state.tabTitleOf(header) == "Tabs")
        #expect(state.tabTitleOf(chat) == "Chat")
        // A frame that is no page, and a console that shares a page's name
        #expect(state.tabTitleOf(state.windows[2]) == nil)
        #expect(state.tabTitleOf(state.windows[3]) == nil)
    }

    @Test func eachListReplacesEverythingAndDropsTheTextOfConsolesNoLongerThere() {
        let state = listed(after: listed(scriptWindow("a"), scriptWindow("b")).afterWindowText("a", windowRows("one")).afterWindowText("b", windowRows("two")), scriptWindow("b"), scriptWindow("c"))
        #expect(state.windows.map(\.name) == ["b", "c"])
        #expect(Set(state.text.keys) == ["b"])
        // A label of a console's name does not keep its text
        #expect(listed(after: state, scriptWindow("b", WindowKind.label)).text.isEmpty)
    }

    @Test func textMayComeBeforeItsWindowAndGoesWithIt() {
        let early = ScriptWindows().afterWindowText("chat", windowRows("hello"))
        #expect(early.text["chat"]?.rows.map(\.text) == ["hello"])
        let described = listed(after: early, scriptWindow("chat"), scriptWindow("other"))
        #expect(Set(described.text.keys) == ["chat"])
        let removed = listed(after: described, scriptWindow("other"))
        #expect(removed.text.isEmpty)
        #expect(removed.windows.map(\.name) == ["other"])
    }

    @Test func theLatestPushedRowsWin() {
        let state = ScriptWindows().afterWindowText("chat", windowRows("one")).afterWindowText("chat", windowRows("one", "two"))
        #expect(state.text["chat"]?.rows.map(\.text) == ["one", "two"])
    }

    @Test func aCommandLineTextWaitsUntilShown() {
        let state = ScriptWindows().afterWindowCommandLine("chat", text: "say hi")
        #expect(state.commandLines == ["chat": "say hi"])
        #expect(state.commandLineShown("chat").commandLines.isEmpty)
    }

    @Test func aLabelsContentIsWhatTheLatestListSays() {
        let hp = scriptWindow("hp", WindowKind.label)
        let state = listed(hp, scriptWindow("mp", WindowKind.label), labels: [LabelInfo(name: "hp", text: "90"), LabelInfo(name: "mp", text: "50")])
        #expect(state.labels.mapValues(\.text) == ["hp": "90", "mp": "50"])
        #expect(Set(listed(after: state, hp, labels: [LabelInfo(name: "hp", text: "80")]).labels.keys) == ["hp"])
    }

    @Test func aTextBoxsContentIsKeptAsTypedUntilItGoes() {
        let notes = scriptWindow("notes", WindowKind.textBox)
        let log = scriptWindow("log", WindowKind.textBox)
        let state = listed(
            notes, log,
            textBoxes: [TextBoxInfo(name: "notes", text: "first", placeholder: "Notes"), TextBoxInfo(name: "log", readOnly: true, tabMovesFocus: true)]
        )
        // What the player typed is kept, as the engine gives it back only with the next list
        let typed = state.textBoxTyped("notes", typed: "first draft", held: "first draft")
        #expect(typed.textBoxes.mapValues(\.text) == ["notes": "first draft", "log": ""])
        #expect(typed.textBoxes["notes"]?.placeholder == "Notes")
        // A box the engine has not described is not made up
        #expect(typed.textBoxTyped("nope", typed: "x", held: "x") == typed)
        // A script setting the text the box had before the player typed is a change
        let reset = listed(after: typed, notes, log, textBoxes: [TextBoxInfo(name: "notes", text: "first"), TextBoxInfo(name: "log")])
        #expect(reset.textBoxes["notes"]?.text == "first")
        #expect(Set(listed(after: state, log, textBoxes: [TextBoxInfo(name: "log")]).textBoxes.keys) == ["log"])
    }

    @Test func aTextBoxsEditChangesOnlyWithAScriptsText() {
        func box(_ text: String, placeholder: String = "Notes") -> TextBoxInfo {
            TextBoxInfo(name: "notes", text: text, placeholder: placeholder)
        }
        func listing(_ state: ScriptWindows, _ boxes: TextBoxInfo...) -> ScriptWindows {
            listed(after: state, scriptWindow("notes", WindowKind.textBox), textBoxes: boxes)
        }
        let state = listing(ScriptWindows(), box("first"))
        let first = state.textBoxEdits["notes"]
        #expect(first != nil)
        // The player's own text is no edit, and the engine's of the same text is none either, whatever else changed
        let typed = state.textBoxTyped("notes", typed: "abc", held: "abc")
        #expect(typed.textBoxEdits["notes"] == first)
        let echoed = listing(typed, box("abc", placeholder: "Other"))
        #expect(echoed.textBoxes["notes"] == box("abc", placeholder: "Other"))
        #expect(echoed.textBoxEdits["notes"] == first)
        // A script's text after it is an edit, even the text the box had before the player typed
        let reset = listing(echoed, box("first"))
        #expect(reset.textBoxes["notes"]?.text == "first")
        #expect(reset.textBoxEdits["notes"] != first)
        #expect(listing(reset, box("first")).textBoxEdits["notes"] == reset.textBoxEdits["notes"])
        // The engine keeping other than what the player typed is an edit too, for the box to show it
        let kept = typed.textBoxTyped("notes", typed: "abc\r", held: "abc")
        #expect(kept.textBoxes["notes"]?.text == "abc")
        #expect(kept.textBoxEdits["notes"] != first)
        // A box that goes takes its edit with it
        #expect(listed(after: reset).textBoxEdits["notes"] == nil)
    }

    @Test func aGaugeIsItsThreeLabelsWithTheFrontsShareOfTheBackAsItsValue() {
        let back = scriptWindow("hp_back", WindowKind.label, x: 10, y: 10, w: 200, h: 20)
        let front = scriptWindow("hp_front", WindowKind.label, x: 10, y: 10, w: 50, h: 20)
        let text = scriptWindow("hp_text", WindowKind.label, x: 10, y: 10, w: 200, h: 20)
        let state = listed(back, front, text, scriptWindow("other", WindowKind.label))
        let gauge = state.gauges["hp_back"]!
        #expect(state.gaugeParts == [back.key: gauge, front.key: gauge, text.key: gauge])
        #expect(gauge.name == "hp")
        #expect(abs(gauge.value - 0.25) < 1e-6)
        #expect(gauge.percent == 25)
        // 29 of 200 is 14.5% as Android's Float has it, which rounds up
        let half = Gauge.of([scriptWindow("x_back", WindowKind.label, w: 200, h: 20), scriptWindow("x_front", WindowKind.label, w: 29, h: 20)])
        #expect(half["x_back"]?.percent == 15)
        #expect(gauge.parts == [back.key, front.key, text.key])

        // Vertical, inset by the back's margins of 2 px: the height decides
        let vertical = Gauge.of([scriptWindow("mp_back", WindowKind.label, w: 24, h: 100), scriptWindow("mp_front", WindowKind.label, x: 2, y: 62, w: 20, h: 36)])
        #expect(abs(vertical["mp_back"]!.value - 0.36) < 1e-6)
        #expect(vertical["mp_back"]!.text == nil)

        // A hidden front is empty; a front in another parent, or with no back, is no gauge
        var hiddenFront = front
        hiddenFront.shown = false
        #expect(Gauge.of([back, hiddenFront])["hp_back"]?.value == 0)
        var elsewhere = front
        elsewhere.parent = "box"
        elsewhere.parentKind = WindowKind.label
        #expect(Gauge.of([back, elsewhere]).isEmpty)
        #expect(Gauge.of([front, text]).isEmpty)
        var console = back
        console.kind = WindowKind.miniConsole
        #expect(Gauge.of([console, front]).isEmpty)
    }

    // A row of one character for each link of ids, each its own run
    private func linkedText(_ ids: Int...) -> WindowText {
        let runs = ids.enumerated().map { ColorRun(start: $0.offset, length: 1, link: $0.element) }
        return WindowText(lineCount: 1, first: 0, rows: [WindowText.Row(text: String(repeating: "x", count: ids.count), runs: runs)])
    }

    private func tooltips(_ links: [String: [Int: ConsoleLink]]) -> [String: [Int: String]] {
        links.mapValues { $0.mapValues(\.tooltip) }
    }

    @Test func aWindowsLinksAreKeptWhileItsTextHasThemOrUntilItGoes() {
        let chat = scriptWindow("chat")
        let side = scriptWindow("side", WindowKind.userWindow)
        let state = listed(chat, side)
            .afterWindowText("chat", linkedText(1, 2))
            .afterWindowText("side", linkedText(1))
            .afterLink("chat", id: 1, ConsoleLink(tooltip: "go there"))
            .afterLink("chat", id: 2, ConsoleLink(tooltip: "stay"))
            .afterLink("side", id: 1, ConsoleLink(tooltip: "look here"))
        #expect(tooltips(state.links) == ["chat": [1: "go there", 2: "stay"], "side": [1: "look here"]])

        // New rows keep what was said of the links still in them, until the app reads them again, and drop the rest
        let newRows = state.afterWindowText("chat", linkedText(2, 3))
        #expect(tooltips(newRows.links) == ["chat": [2: "stay"], "side": [1: "look here"]])
        #expect(tooltips(newRows.afterLink("chat", id: 2, ConsoleLink(tooltip: "stay now")).links)["chat"] == [2: "stay now"])
        #expect(tooltips(state.afterWindowText("chat", windowRows("go", "on")).links) == ["side": [1: "look here"]])
        // A run cut to nothing by the row's end holds no link
        var past = linkedText(1)
        past.rows[0].runs.append(ColorRun(start: 1, length: 3, link: 2))
        #expect(tooltips(state.afterWindowText("chat", past).links)["chat"] == [1: "go there"])
        #expect(Set(listed(after: state, side).links.keys) == ["side"])
        // A label of the same name is another window
        #expect(Set(listed(after: state, scriptWindow("chat", WindowKind.label), side).links.keys) == ["side"])
        #expect(Set(listed(after: state, chat).links.keys) == ["chat"])
    }

    @Test func aLinkOfTheMainConsoleOrOfAConsoleWithNoTextIsNotKept() {
        let state = listed(scriptWindow("chat")).afterWindowText("chat", windowRows("go"))
        #expect(state.afterLink("", id: 1, ConsoleLink(tooltip: "the main console's")) == state)
        #expect(state.afterLink("main", id: 1, ConsoleLink(tooltip: "the main console's")) == state)
        #expect(state.afterLink("gone", id: 1, ConsoleLink(tooltip: "no text")) == state)
    }

    @Test func theCharacterWidthNarrowsWithEachGridAndStartsAgainWhenTheFontChanges() {
        // 100 columns in 800 px: more than 800/101, at most 8
        var state = ScriptWindows().afterMainArea(mudletArea(0, 0, columns: 100, rows: 30, textX: 0, textY: 0, textW: 800, textH: 600))
        #expect(state.charWidth == CharWidth(800 / 101.0, 8.0))
        // 120 columns in 970 px: (970/121, 970/120] = (8.016, 8.083], which leaves (8.016, 8] empty: a new font
        state = state.afterMainArea(mudletArea(0, 0, columns: 120, rows: 30, textX: 0, textY: 0, textW: 970, textH: 600))
        #expect(state.charWidth == CharWidth(970 / 121.0, 970 / 120.0))
        // 110 columns in 885 px: (7.98, 8.045], narrowing it to (8.016, 8.045]
        state = state.afterMainArea(mudletArea(0, 0, columns: 110, rows: 30, textX: 0, textY: 0, textW: 885, textH: 600))
        #expect(state.charWidth == CharWidth(970 / 121.0, 885 / 110.0))
        #expect(abs(state.charWidth!.estimate - (970 / 121.0 + 885 / 110.0) / 2) < 1e-9)
    }

    @Test func aGridAtMudletsFloorSaysNothingOfTheFont() {
        let state = ScriptWindows().afterMainArea(mudletArea(300, 200, columns: CharWidth.minColumns, rows: 10, textX: 0, textY: 0, textW: 200, textH: 200))
        #expect(state.charWidth == nil)
        #expect(state.mainArea?.size.width == 300)
    }

    @Test func aConsolesColourKeepsItsAlphaSoATransparentOneShowsWhatIsUnderIt() {
        var green = scriptWindow("chat")
        green.background = ColorRun.rgb(0x008000)
        for (alpha, expected) in [(0, 0.0), (128, 128 / 255.0), (255, 1.0)] {
            green.backgroundAlpha = alpha
            #expect(green.backgroundColor == ConsoleColor(rgb: 0x008000, alpha: expected))
        }
    }

    @Test func aWindowWithNoColourHasNoneAndBlackIsAColour() {
        #expect(scriptWindow("chat").backgroundColor == nil)
        var black = scriptWindow("chat")
        black.background = ColorRun.rgbFlag
        black.backgroundAlpha = 64
        #expect(black.backgroundColor == ConsoleColor(rgb: 0, alpha: 64 / 255.0))
    }

    @Test func anAlphaPastTheEndsIsTheEnd() {
        var green = scriptWindow("chat")
        green.background = ColorRun.rgb(0x008000)
        green.backgroundAlpha = 999
        #expect(green.backgroundColor == ConsoleColor(rgb: 0x008000, alpha: 1))
        green.backgroundAlpha = -5
        #expect(green.backgroundColor == ConsoleColor(rgb: 0x008000, alpha: 0))
    }
}
