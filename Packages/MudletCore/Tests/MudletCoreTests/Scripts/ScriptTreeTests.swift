import Testing

@testable import MudletCore

// The script library's tree, search and the item page's edits, which need no engine: Android's ScriptTreeTest
@Suite struct ScriptTreeTests {
    private func node(_ id: Int, _ parent: Int, _ name: String, folder: Bool = false, summary: String = "", package: String = "", pinned: Bool = false) -> ScriptItemInfo {
        ScriptItemInfo(id: id, parent: parent, name: name, folder: folder, enabled: true, active: true, package: package, summary: summary, pinned: pinned)
    }

    // Combat/Hits/"You hit", Combat/"Flee", "Greet", as the engine lists them depth first
    private var triggers: [ScriptItemInfo] {
        [node(1, 0, "Combat", folder: true), node(2, 1, "Hits", folder: true), node(3, 2, "You hit"), node(4, 1, "Flee"), node(5, 0, "Greet")]
    }

    @Test func aFolderHasOnlyWhatIsDirectlyInIt() {
        #expect(triggers.children(of: 0).map(\.id) == [1, 5])
        #expect(triggers.children(of: 1).map(\.id) == [2, 4])
        #expect(triggers.children(of: 3).isEmpty)
    }

    @Test func theBreadcrumbGoesFromTheTopDown() {
        #expect(triggers.path(to: 2).map(\.name) == ["Combat", "Hits"])
        #expect(triggers.path(to: 0).isEmpty)
        #expect(triggers.path(to: 99).isEmpty, "a folder not listed has no path")
        let loop = [node(1, 2, "A", folder: true), node(2, 1, "B", folder: true)]
        #expect(loop.path(to: 2).map(\.name) == ["A", "B"], "parents that loop end")
    }

    @Test func aSearchFindsNamesOfEveryKindWithWhereTheyLive() {
        let aliases = [node(1, 0, "hit them")]
        let found = searchScripts("HIT", lists: [.trigger: triggers, .alias: aliases])
        #expect(found.map(\.item.name) == ["Hits", "You hit", "hit them"])
        #expect(found[1].folders.map(\.name) == ["Combat", "Hits"])
        #expect(found[2].kind == .alias)
        #expect(searchScripts("flee greet", lists: [.trigger: triggers]).isEmpty)
        #expect(searchScripts("hït", lists: [.alias: aliases]).count == 1, "whatever the accents")
    }

    private func place(_ id: Int, _ field: ScriptSearchField, _ index: Int = 0) -> ScriptSearchMatch {
        ScriptSearchMatch(kind: .trigger, item: id, field: field, index: index, text: "send(\"hp\")", start: 6)
    }

    @Test func aSearchAddsWhereTheEngineFoundTheTextToTheItemsItFound() {
        let answer = ScriptSearchAnswer(
            text: "hp", options: .init(),
            search: ScriptSearch(matches: [place(4, .lua, 2), place(3, .name), place(4, .lua, 5)]))
        let found = searchScripts("hp", lists: [.trigger: triggers], found: answer)
        #expect(found.map(\.item.name) == ["You hit", "Flee"], "in the list's order, not the engine's")
        #expect(found[0].places.isEmpty, "a name is on its row already")
        #expect(found[1].places.map(\.index) == [2, 5])
        #expect(found[1].folders.map(\.name) == ["Combat"])
    }

    @Test func aSearchByTheEngineIsUsedOnlyForWhatItWasAskedAndTheOptionsLeaveTheNamesToIt() {
        let lists: [ScriptItemKind: [ScriptItemInfo]] = [.trigger: triggers]
        let caseSensitive = ScriptSearchOptions(caseSensitive: true)
        let answer = ScriptSearchAnswer(text: "hp", options: caseSensitive, search: ScriptSearch(matches: [place(4, .command)]))
        #expect(searchScripts("hpx", lists: lists, options: caseSensitive, found: answer).isEmpty, "not for other text")
        #expect(searchScripts("hp", lists: lists, found: answer).isEmpty, "not for other options")
        #expect(searchScripts("hp", lists: lists, options: caseSensitive, found: answer).map(\.item.name) == ["Flee"])
        #expect(searchScripts("Greet", lists: lists, options: .init(wholeWord: true)).isEmpty, "with an option, only the engine knows")
        #expect(searchScripts("Greet", lists: lists).map(\.item.name) == ["Greet"])
    }

    @Test func whatASearchMatchedIsMarkedInItsTextWithoutTheIndent() {
        func parts(_ text: String, _ start: Int, _ length: Int) -> [String] {
            let parts = ScriptSearchMatch(text: text, start: start).parts(length: length)
            return [parts.before, parts.found, parts.after]
        }
        #expect(parts("    send(\"hp\")", 10, 2) == ["send(\"", "hp", "\")"])
        #expect(parts("\t\tif x", 1, 3) == ["", "\tif", " x"], "a query that begins with a space keeps it")
        #expect(parts("🐉 hp", 3, 2) == ["🐉 ", "hp", ""], "counted as the engine counts, in UTF-16 units")
        let far = String(repeating: "x", count: 180) + "0123456789 if not "
        #expect(parts(far + "hp", 198, 2) == ["…6789 if not ", "hp", ""], "in a row's first lines")
        #expect(parts("hp", 1, 9) == ["h", "p", ""])
        #expect(parts("hp", 9, 2) == ["hp", "", ""])
    }

    @Test func aSearchSaysThatItStoppedOnlyOfWhatItWasAsked() {
        func answer(more: Bool) -> ScriptSearchAnswer {
            ScriptSearchAnswer(text: "hp", options: .init(), search: ScriptSearch(matches: [place(4, .lua)], more: more))
        }
        #expect(answer(more: true).stoppedShort(of: "hp", options: .init()))
        #expect(!answer(more: true).stoppedShort(of: "hpx", options: .init()))
        #expect(!answer(more: true).stoppedShort(of: "hp", options: .init(wholeWord: true)))
        #expect(!answer(more: false).stoppedShort(of: "hp", options: .init()))
    }

    @Test func aSearchFindsWhatShowsUnderAName() {
        let timers = [node(1, 0, "Heal", summary: "00:00:02.500")]
        let keys = [node(1, 0, "North", summary: "keypad + 8")]
        let found = searchScripts("keypad", lists: [.timer: timers, .key: keys])
        #expect(found.map(\.kind) == [.key])
        #expect(searchScripts("02.5", lists: [.timer: timers]).map(\.item.name) == ["Heal"])
    }

    @Test func aPatternMovesWithinTheList() {
        let patterns = ["a", "b", "c"].map { TriggerPattern($0, .substring) }
        #expect(patterns.moved(from: 0, to: 1).map(\.text) == ["b", "a", "c"])
        #expect(patterns.moved(from: 2, to: 1).map(\.text) == ["a", "c", "b"])
        #expect(patterns.moved(from: 2, to: 3) == patterns)
        #expect(patterns.moved(from: -1, to: 0) == patterns)
    }

    @Test func aColourPatternReadsAsMudletDecodesIt() {
        #expect(ColorPattern.parse("ANSI_COLORS_F{1}_B{IGNORE}") == ColorPattern(foreground: 1, background: ColorPattern.anyColor))
        #expect(ColorPattern.parse("ANSI_COLORS_F{DEFAULT}_B{255}") == ColorPattern(foreground: ColorPattern.defaultColor, background: 255))
        #expect(ColorPattern.parse("red") == ColorPattern(foreground: ColorPattern.anyColor, background: ColorPattern.anyColor))
        #expect(ColorPattern.parse("ANSI_COLORS_F{x}_B{1}").matchesNothing)
    }

    @Test func aColourPatternWritesAsMudletEncodesIt() {
        #expect(ColorPattern(foreground: 1, background: ColorPattern.anyColor).text == "ANSI_COLORS_F{1}_B{IGNORE}")
        #expect(ColorPattern(foreground: ColorPattern.defaultColor, background: 4).text == "ANSI_COLORS_F{DEFAULT}_B{4}")
        #expect(ColorPattern(foreground: ColorPattern.anyColor, background: ColorPattern.anyColor).text == "", "matches nothing")
    }

    @Test func aPatternChangesTypeKeepingWhatStillMeansSomething() {
        let text = TriggerPattern("You hit", .substring)
        #expect(text.with(type: .regex) == TriggerPattern("You hit", .regex))
        #expect(text.with(type: .spacer) == TriggerPattern("1", .spacer))
        #expect(TriggerPattern("3", .spacer).with(type: .exact) == TriggerPattern("", .exact))
        #expect(text.with(type: .color) == TriggerPattern("", .color), "text that names no colours")
        let colour = TriggerPattern("ANSI_COLORS_F{1}_B{IGNORE}", .regex).with(type: .color)
        #expect(colour.text == "ANSI_COLORS_F{1}_B{IGNORE}")
        #expect(colour.with(type: .substring) == TriggerPattern("", .substring), "what a colour names goes with it")
        #expect(TriggerPattern.new(.spacer).text == "1")
        #expect(TriggerPattern.new(.regex).text == "")
    }

    private let trigger = ScriptItemDetails.Trigger(patterns: [TriggerPattern("You hit", .startOfLine)])

    @Test func matchAllKeepsItsLinesWithinWhatTheDesktopAllows() {
        #expect(trigger.withMatchAll(true).lineDelta == 0)
        #expect(trigger.withMatchAll(true, lines: 5).lineDelta == 5)
        #expect(trigger.withMatchAll(true, lines: 5000).lineDelta == ScriptItemDetails.Trigger.maxMatchLines)
        var five = trigger
        five.lineDelta = 5
        #expect(five.withMatchAll(false).lineDelta == -1)
        #expect(five.withMatchAll(true).lineDelta == 5, "All again keeps the lines it had")
    }

    @Test func aDraftDiffersOnlyInWhatThePageEdits() {
        let saved = ScriptItem(id: 3, parent: 2, name: "You hit", script: "echo('hit')", details: .trigger(trigger))
        var other = saved
        other.enabled = false
        #expect(!other.changed(from: saved))
        other = saved
        other.name = "Hit"
        #expect(other.changed(from: saved))
        other = saved
        other.script = ""
        #expect(other.changed(from: saved))
        other = saved
        var matchAll = trigger
        matchAll.matchAll = true
        other.details = .trigger(matchAll)
        #expect(other.changed(from: saved))
        #expect(saved.changed(from: nil), "nothing saved to compare with")
    }

    @Test func aTimeSplitsIntoTheEditorsFourFields() {
        let time = 2 * 3_600_000 + 3 * 60_000 + 4 * 1_000 + 5
        #expect(TimePart.allCases.map { $0.of(time) } == [2, 3, 4, 5])
        #expect(TimePart.allCases.map { $0.of(TimePart.minutes.set(59, in: time)) } == [2, 59, 4, 5], "only its own part changes")
        #expect(TimePart.milliseconds.set(750, in: 0) == 750)
        #expect(TimePart.hours.set(99, in: 0) == 23 * 3_600_000, "a part is held to its range")
        #expect(TimePart.seconds.set(-1, in: 5_000) == 0)
        let most = TimePart.allCases.reduce(0) { $1.set($1.max, in: $0) }
        #expect(most == 86_399_999, "the most the four fields give is a millisecond under a day")
    }

    @Test func theKeysToPickAreNamedOrWritten() {
        #expect(QtKeys.symbol(QtKeys.f1) == "F1")
        #expect(QtKeys.symbol(QtKeys.f1 + 11) == "F12")
        #expect(QtKeys.symbol(QtKeys.f1 + 12) == nil, "F13 is not offered")
        #expect(QtKeys.symbol(0x38) == "8")
        #expect(QtKeys.symbol(0x41) == "A")
        #expect(QtKeys.symbol(0x2b) == "+")
        #expect(QtKeys.symbol(QtKeys.escape) == nil, "a named key is given its name by the screen")
        #expect(Set(QtKeys.pickable).count == QtKeys.pickable.count, "no key is offered twice")
        #expect(QtKeys.pickable.allSatisfy { QtKeys.named.contains($0) || QtKeys.symbol($0) != nil })
        #expect(!QtKeys.pickable.contains(0), "0 is no key, and has a choice of its own")
    }

    @Test func theKeysHeldAreBitsOfQtsModifiers() {
        let controlKeypad = 0x2400_0000
        #expect(heldKeys(controlKeypad) == [.control, .keypad])
        #expect(heldKeys(0).isEmpty)
        #expect(withHeld(controlKeypad, .shift, true) == 0x2600_0000)
        #expect(withHeld(controlKeypad, .control, false) == 0x2000_0000)
        #expect(withHeld(controlKeypad, .control, true) == controlKeypad, "holding one twice changes nothing")
        let groupSwitch = 0x4000_0000
        #expect(withHeld(groupSwitch, .shift, true) == groupSwitch | 0x0200_0000, "a bit with no switch is kept")
    }

    @Test func aKeyTheAppCannotNameGoesByTheEnginesName() {
        func key(_ name: String) -> ScriptItemDetails.Key { .init(key: 0x0100_0020, modifiers: 0x0400_0000, keyName: name) }
        #expect(key("control + Shift").engineKeyName == "Shift")
        #expect(key("Shift").engineKeyName == "Shift")
        #expect(key("").engineKeyName == "")
    }

    // A package's folder with a toolbar and its menu, then the player's toolbar with a button, and a button outside any
    private var buttons: [ScriptItemInfo] {
        [
            node(1, 0, "ui-pack", folder: true, package: "ui-pack"), node(2, 1, "Bar", folder: true, package: "ui-pack"),
            node(3, 2, "More", folder: true, package: "ui-pack"), node(4, 0, "Mine", folder: true), node(5, 4, "Sword"),
            node(6, 4, "Spells", folder: true), node(7, 0, "Loose"),
        ]
    }

    @Test func aButtonsFolderIsAToolbarAMenuOrAPackages() {
        let buttons = buttons
        func part(_ id: Int) -> ButtonPart { buttons.buttonPart(buttons.first { $0.id == id }!) }
        #expect(part(1) == .package)
        #expect(part(2) == .toolbar, "a folder in a package's folder is a toolbar")
        #expect(part(3) == .menu)
        #expect(part(4) == .toolbar)
        #expect(part(5) == .button)
        #expect(part(6) == .menu)
        #expect(part(7) == .button)
        #expect([ScriptItemInfo]().buttonPart(buttons[1]) == .menu, "until its folder is listed, a folder inside another is a menu")
    }

    @Test func aTriggerWithNoPatternHasARowReadyWhichIsNoChangeUntilTypedIn() {
        let new = ScriptItemDetails.Trigger()
        #expect(new.patternRows == [TriggerPattern("", .substring)])
        #expect(new.patterns.isEmpty)
        let typed = new.withRow(TriggerPattern("You hit", .substring), at: 0)
        #expect(typed.patterns == [TriggerPattern("You hit", .substring)])
        #expect(typed.withRow(TriggerPattern("", .substring), at: 0) == new, "emptied again, it is as it was")
        #expect(new.withRow(TriggerPattern("", .prompt), at: 0).patterns == [TriggerPattern("", .prompt)])
        #expect(new.withNewRow().patterns.count == 2, "one more than is seen")
        #expect(typed.withNewRow().patternRows.map(\.text) == ["You hit", ""])
        #expect(typed.withRow(TriggerPattern("no", .exact), at: 1) == typed)
        #expect(new.withNewRow().withoutRow(at: 1) == new, "as it was before the row was added")
        #expect(typed.withoutRow(at: 0) == new)
        #expect(new.withoutRow(at: 0) == new)
        #expect(new.withRow(TriggerPattern("", .regex), at: 0) != new, "a type picked before its text is kept")
    }

    @Test func theLibraryOffersWhatMudletTakesWhereItIs() {
        #expect(ScriptAdds(kind: .trigger, parent: nil) == .itemAndFolder)
        #expect(ScriptAdds(kind: .trigger, parent: triggers[0]) == .itemAndFolder)
        #expect(ScriptAdds(kind: .trigger, parent: triggers[4]) == .nothing, "only a folder is added to")
        #expect(ScriptAdds(kind: .button, parent: nil) == .toolbar, "the buttons' top level takes toolbars")
        #expect(ScriptAdds(kind: .button, parent: buttons[0]) == .toolbar, "and so does a package's folder")
        #expect(ScriptAdds(kind: .trigger, parent: buttons[0]) == .itemAndFolder, "a package's folder of triggers takes triggers")
        #expect(ScriptAdds(kind: .button, parent: buttons[3]) == .itemAndFolder)
        #expect(ScriptAdds(kind: .button, parent: buttons[4]) == .nothing)
    }

    @Test func anItemMovesToAFolderNotWhereItIsNorIntoItself() {
        let triggers = triggers
        func targets(_ id: Int) -> [String?] { triggers.moveTargets(.trigger, item: triggers.first { $0.id == id }!).map { $0?.name } }
        #expect(targets(3) == [nil, "Combat"])
        #expect(targets(1) == [], "nor into a folder inside it")
        #expect(targets(2) == [nil])
        #expect(targets(5) == ["Combat", "Hits"], "folders only, not a trigger to chain from")
    }

    @Test func aFolderDeletedWithItsUndoOfferedIsHiddenWithWhatIsInItAndTakesNoMove() {
        let shown = triggers.withoutHidden(.trigger, [ScriptItemKey(.trigger, 1), ScriptItemKey(.alias, 5)])
        #expect(shown.map(\.name) == ["Greet"], "another kind's id is not this kind's")
        #expect(shown.moveTargets(.trigger, item: shown[0]).isEmpty)
    }

    @Test func aButtonMovesIntoAToolbarAndAFolderOfButtonsAnywhere() {
        let buttons = buttons
        func targets(_ id: Int) -> [String?] { buttons.moveTargets(.button, item: buttons.first { $0.id == id }!).map { $0?.name } }
        #expect(targets(5) == ["Bar", "More", "Spells"], "a button only where buttons are drawn")
        #expect(targets(6) == [nil, "ui-pack", "Bar", "More"], "a menu becomes a toolbar where toolbars go")
        #expect(targets(7) == ["Bar", "More", "Mine", "Spells"])
        #expect(targets(1) == ["Mine", "Spells"], "a package's own folder moves, as on the desktop, but not into itself")
    }

    @Test func aPackagesFolderMovesAndAModulesStays() {
        let items = [node(1, 0, "Mine", folder: true), node(2, 0, "pack", folder: true, package: "pack"), node(3, 2, "Hit", package: "pack")]
        var module = items
        module[1].pinned = true
        #expect(items.moveTargets(.trigger, item: items[1]).map { $0?.name } == ["Mine"])
        #expect(items.stays(items[1]) == nil)
        #expect(items.stepPosition(items[1], up: true, shown: items) == 0)
        #expect(module.moveTargets(.trigger, item: module[1]).isEmpty)
        #expect(module.stays(module[1]) == .module)
        #expect(module.stepPosition(module[1], up: true, shown: module) == nil)
        #expect(module.moveTargets(.trigger, item: module[2]).map { $0?.name } == [nil, "Mine"], "what is in a module moves")
        #expect(module.stepPosition(module[0], up: false, shown: module) == nil, "Mudlet does not keep a place past its folder")
        let more = module + [node(4, 0, "Last")]
        #expect(more.stepPosition(more[0], up: false, shown: more) == 2, "so a step goes on past the next")
        #expect(module.filter(module.inModule).map(\.name) == ["pack", "Hit"])
        #expect(items.filter(items.inModule).isEmpty)
    }

    @Test func aPackagesFolderIsKnownWhereverItIs() {
        let items = [
            node(1, 0, "Bar", folder: true), node(2, 1, "pack", folder: true, package: "pack"),
            node(3, 2, "Its menu", folder: true, package: "pack"), node(4, 0, "other", folder: true, package: "other"),
            node(5, 4, "its bar", folder: true, package: "other"),
        ]
        #expect(items.filter(items.isPackageFolder).map(\.name) == ["pack", "other"])
        #expect(items.buttonPart(items[1]) == .package, "the engine still changes nothing of it")
        #expect(items.buttonPart(items[2]) == .menu, "what is in it is no toolbar there")
        #expect(items.buttonPart(items[4]) == .toolbar)
        #expect(ScriptAdds(kind: .button, parent: items[1]) == .itemAndFolder, "and it takes buttons")
    }

    @Test func aMenuIsStillAMenuOnceItsToolbarHasLeftItsPackage() {
        let opened = node(2, 1, "Menu", folder: true, package: "pack")
        let listed = [node(1, 0, "Bar", folder: true), node(2, 1, "Menu", folder: true)]
        #expect(listed.buttonPart(opened) == .menu, "by what is listed, as its open page has what it was")
    }

    @Test func aStepGoesPastTheNextItemThePlayerSees() {
        let items = [
            node(1, 0, "A"), node(2, 0, "Gone"), node(3, 0, "Folder", folder: true), node(4, 3, "In it"), node(5, 0, "B"),
            node(6, 5, "Chained"),
        ]
        let shown = items.filter { $0.id != 2 }
        func step(_ id: Int, up: Bool, alike: Bool = false) -> Int? {
            items.stepPosition(items.first { $0.id == id }!, up: up, shown: shown, alike: alike)
        }
        #expect(step(1, up: true) == nil, "the first")
        #expect(step(1, up: false) == 2, "past the hidden one and the folder")
        #expect(step(3, up: true) == 0, "before both")
        #expect(step(3, up: false) == 3)
        #expect(step(5, up: false) == nil, "the last")
        #expect(step(5, up: true, alike: true) == 0, "over items alone, for a page that lists folders after them")
        #expect(step(3, up: true, alike: true) == nil)
        #expect(step(4, up: true) == nil, "alone in its folder")
        #expect(step(6, up: true) == nil, "the engine puts nothing in an item that is no folder")
        #expect(items.stays(items[5]) == .insideItem)
    }

    @Test func anItemWithOthersInItIsGoneIntoAsAFolderIs() {
        #expect(triggers[0].holdsItems(children: 0))
        #expect(triggers[4].holdsItems(children: 2), "a trigger others chain from")
        #expect(!triggers[4].holdsItems(children: 0))
    }

    @Test func aRowSaysTheOneThingMostWorthSaying() {
        var item = node(5, 0, "Greet", package: "pack")
        #expect(item.rowStatus(children: 0) == .fromPackage("pack"))
        item.package = ""
        #expect(item.rowStatus(children: 0) == nil, "the player's own, running")
        item.package = "pack"
        #expect(item.rowStatus(children: 2) == .holds(2), "it holds others")
        item.active = false
        #expect(item.rowStatus(children: 2) == .idle)
        item.enabled = false
        #expect(item.rowStatus(children: 2) == .off, "off comes before idle")
        item.folder = true
        #expect(item.rowStatus(children: 0) == .holds(0), "a folder says what it has, on or off")
        item.error = "no time"
        #expect(item.rowStatus(children: 3) == .notRunning("no time"), "an error comes first")
    }
}
