import MudletCore
import MudletCoreTesting
import Observation
import Testing

// Where the One page design's list is, over the fake engine: folding an item, however it is folded, applies it
@MainActor @Suite struct OnePagePlaceTests {
    let engine = FakeEngine()
    let library: ScriptLibrary
    let combat: ScriptItemKey
    let hit: ScriptItemKey
    let kick: ScriptItemKey

    init() {
        let folder = engine.scripts.put(ScriptItem(id: 0, name: "Combat", folder: true, details: .trigger(.init())))
        combat = ScriptItemKey(.trigger, folder)
        hit = ScriptItemKey(
            .trigger, engine.scripts.put(ScriptItem(id: 0, parent: folder, name: "You hit", details: .trigger(.init()))))
        kick = ScriptItemKey(
            .alias, engine.scripts.put(ScriptItem(id: 0, name: "kick", details: .alias(.init()))))
        library = ScriptLibrary(engine: engine)
        for kind in ScriptItemKind.allCases { library.ask(kind) }
    }

    private func rename(_ key: ScriptItemKey, _ name: String) throws {
        var draft = try #require(library.item(key))
        draft.name = name
        library.edit(draft)
    }

    @Test func foldingAppliesWhatWasChangedAndGoesToTheRow() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        #expect(place.unfolded == hit)
        #expect(place.target == hit)
        try rename(hit, "Hit")
        place.target = nil
        place.fold(in: library)
        #expect(place.unfolded == nil)
        #expect(place.target == hit)
        #expect(library.saved[hit]?.name == "Hit")
        #expect(library.drafts[hit] == nil)
    }

    // Which its switch shows
    @Test func unfoldingListsAnItemAgainThatAScriptSwitched() throws {
        try engine.enableScriptItem(.alias, item: kick.id, enabled: false)
        var place = OnePagePlace()
        place.unfold(kick, in: library)
        #expect(library.lists[.alias]?.first?.enabled == false)
        try engine.enableScriptItem(.alias, item: kick.id, enabled: true)
        place.reopen(in: library)
        #expect(library.lists[.alias]?.first?.enabled == true)
    }

    @Test func unfoldingAnotherAppliesTheFirst() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.unfold(kick, in: library)
        #expect(place.unfolded == kick)
        #expect(library.saved[hit]?.name == "Hit")
        #expect(library.saved[kick]?.name == "kick")
    }

    @Test func foldingWhatWasNotChangedAppliesNothing() {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        place.fold(in: library)
        #expect(library.notices.isEmpty)
    }

    @Test func aDeletedItemFoldsWithItsDraftKeptForUndo() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        library.deleteLater(hit, name: "You hit")
        place.foldDeleted()
        #expect(place.unfolded == nil)
        library.keep(hit)
        #expect(library.saved[hit]?.name == "You hit")
        #expect(library.drafts[hit]?.name == "Hit")
    }

    @Test func showingAnItemOpensWhatHidesItAndUnfoldsIt() {
        var place = OnePagePlace()
        place.only = .alias
        place.toggle(ScriptItemKey(.trigger, 0))
        place.toggle(combat)
        place.toggle(ScriptItemKey(.alias, 0))
        place.show(hit, in: library)
        #expect(place.only == .trigger)
        #expect(place.collapsed == [ScriptItemKey(.alias, 0)])
        #expect(place.unfolded == hit)
    }

    @Test func showingAFolderShowsWhatIsInItAndLeavesItFolded() {
        var place = OnePagePlace()
        place.toggle(combat)
        place.show(combat, in: library)
        #expect(place.only == nil, "all the kinds stay shown")
        #expect(place.collapsed.isEmpty)
        #expect(place.unfolded == nil)
        #expect(place.target == combat)
        place.show(combat, in: library, unfoldsFolder: true)
        #expect(place.unfolded == combat, "as for an error its Lua raised")
    }

    @Test func showingALineOfAnItemsLuaIsForThatItemAlone() {
        var place = OnePagePlace()
        place.show(hit, in: library, line: 12)
        #expect(place.unfolded == hit)
        #expect(place.line == 12)
        #expect(place.target == nil, "else the list would go to the item's top")
        place.show(hit, in: library, line: 3)
        #expect(place.line == 3, "another error of the item unfolded")
        place.show(kick, in: library)
        #expect(place.line == nil)
        #expect(place.target == kick)
    }

    @Test func aHeadingTurnsWhatIsUnderItOffAndOn() {
        var place = OnePagePlace()
        place.toggle(combat)
        #expect(place.collapsed == [combat])
        place.toggle(combat)
        #expect(place.collapsed.isEmpty)
    }

    @Test func theItemUnfoldedIsBroughtIntoViewWhenShownAgain() {
        var place = OnePagePlace()
        place.show(hit, in: library)
        place.target = nil
        place.show(hit, in: library)
        #expect(place.target == hit)
        #expect(place.unfolded == hit)
    }

    @Test func anItemItsHeadingHidesIsFoldedAndApplied() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.foldHidden(in: library)
        #expect(place.unfolded == hit, "still listed")
        place.toggle(combat)
        place.foldHidden(in: library)
        #expect(place.unfolded == nil)
        #expect(library.saved[hit]?.name == "Hit")
    }

    @Test func anItemWhoseKindIsNotShownIsFoldedAndApplied() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.only = .alias
        place.foldHidden(in: library)
        #expect(place.unfolded == nil)
        #expect(library.saved[hit]?.name == "Hit")
    }

    @Test func anItemInAFolderDeletedIsFoldedAndNotApplied() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        library.deleteLater(combat, name: "Combat")
        place.foldHidden(in: library)
        #expect(place.unfolded == nil)
        #expect(library.saved[hit]?.name == "You hit")
        library.commitDelete(combat)
        #expect(!library.notices.contains { if case .refused = $0 { true } else { false } })
    }

    @Test func closingTheLibraryKeepsADraftThatDoesNotCompile() throws {
        engine.scripts.luaCheck = { $0 == "end" ? LuaProblem(line: 1, message: "unexpected symbol") : nil }
        library.open(hit)
        var draft = try #require(library.item(hit))
        draft.script = "end"
        library.edit(draft)
        library.applyUnlessItBreaks(hit)
        #expect(library.drafts[hit]?.script == "end")
        #expect(library.luaProblem(hit)?.line == 1, "which its row then says")
        #expect(library.saved[hit]?.script == "")
        draft.script = "send('hit')"
        library.edit(draft)
        library.applyUnlessItBreaks(hit)
        #expect(library.saved[hit]?.script == "send('hit')")
        #expect(library.drafts[hit] == nil)
    }

    @Test func closingTheLibrarySavesWhatElseWasChangedOfAnItemWhoseLuaNeverCompiled() throws {
        engine.scripts.luaCheck = { $0 == "end" ? LuaProblem(line: 1, message: "unexpected symbol") : nil }
        library.open(hit)
        var draft = try #require(library.item(hit))
        draft.script = "end"
        library.edit(draft)
        library.apply(hit)
        try rename(hit, "Hit")
        library.applyUnlessItBreaks(hit)
        #expect(library.saved[hit]?.name == "Hit")
        #expect(library.drafts[hit] == nil)
    }

    @Test func anItemAScriptDeletedSaysWhyItDoesNotUnfold() throws {
        try engine.deleteScriptItem(.alias, item: kick.id)
        var place = OnePagePlace()
        place.unfold(kick, in: library)
        #expect(place.unfolded == nil)
        guard case .refused = library.notices.last else {
            Issue.record("nothing said: \(library.notices)")
            return
        }
        #expect(library.lists[.alias]?.isEmpty == true, "and it is listed no more")
    }

    @Test func anItemAScriptDeletedKeepsWhatWasTypedInItUntilDiscarded() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        try engine.deleteScriptItem(.trigger, item: hit.id)
        library.ask(.trigger)
        let gone = PageEntry.gone(PageEntry.Gone(key: hit, name: "Hit"))
        #expect(place.entries(in: library).first == gone)
        place.foldHidden(in: library)
        #expect(place.unfolded == hit, "it has a row, so it stays")
        place.tellGone(in: library)
        #expect(place.target == hit)
        #expect(library.notices.contains { if case .refused = $0 { true } else { false } }, "and says why")
        // It keeps its row as another unfolds and as the library closes, and unfolds from it
        place.unfold(kick, in: library)
        #expect(place.unfolded == kick)
        library.close()
        #expect(place.entries(in: library).first == gone)
        place.unfold(hit, in: library)
        #expect(place.unfolded == hit)
        place.reopen(in: library)
        #expect(place.unfolded == hit)
        #expect(library.item(hit)?.name == "Hit")
        #expect(pageSections(place.entries(in: library), unfolded: hit).first == .unfolded(hit))
        place.discard(in: library)
        #expect(place.unfolded == nil)
        #expect(!place.entries(in: library).contains(gone))
    }

    @Test func anItemFoundDeletedAsItFoldsKeepsWhatWasTyped() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        try engine.deleteScriptItem(.trigger, item: hit.id)
        place.fold(in: library)
        #expect(place.unfolded == nil)
        #expect(place.entries(in: library).first?.key == hit)
        #expect(library.drafts[hit]?.name == "Hit")
    }

    @Test func whatWasTypedInAnItemGoesWithTheFolderThePlayerDeletes() throws {
        library.open(hit)
        try rename(hit, "Hit")
        library.deleteLater(combat, name: "Combat")
        #expect(library.goneDrafts.isEmpty, "it can be undone")
        library.commitDelete(combat)
        #expect(library.goneDrafts.isEmpty)
        #expect(library.drafts.isEmpty)
    }

    @Test func whatAScriptMovedOutOfTheFolderDeletedKeepsWhatWasTyped() throws {
        library.open(hit)
        try rename(hit, "Hit")
        library.deleteLater(combat, name: "Combat")
        try engine.moveScriptItem(.trigger, item: hit.id, parent: 0, position: 0)
        library.commitDelete(combat)
        #expect(library.lists[.trigger]?.map(\.id) == [hit.id])
        #expect(library.drafts[hit]?.name == "Hit")
    }

    // A folded row or a heading too, which VoiceOver goes to; an item unfolded in a folder moved would be folded, and so
    // applied, where nobody asked
    @Test func whatIsMovedIntoAFolderClosedShowsThere() throws {
        let den = ScriptItemKey(
            .trigger, engine.scripts.put(ScriptItem(id: 0, name: "Den", folder: true, details: .trigger(.init()))))
        library.ask(.trigger)
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.toggle(den)
        library.move(combat, into: den.id)
        place.reveal(combat, in: library)
        #expect(place.entries(in: library).contains { $0.key == combat })
        place.foldHidden(in: library)
        #expect(place.unfolded == hit)
        #expect(library.drafts[hit]?.name == "Hit")
        // Its own folding is the player's
        place.toggle(combat)
        place.reveal(combat, in: library)
        #expect(place.collapsed == [combat])
    }

    @Test func theUndoOfferedIsTheLastApplys() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.unfold(kick, in: library)
        try rename(kick, "Kick")
        place.fold(in: library)
        let applied = library.notices.compactMap { if case .applied(let item, _, _) = $0 { item.key } else { nil } }
        #expect(applied == [kick])
    }

    @Test func discardingLeavesAnItemStillThereUnfolded() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        place.discard(in: library)
        #expect(place.unfolded == hit)
        #expect(library.drafts[hit] == nil)
    }

    @Test func typingInAnItemWithNoProblemTellsNoReaderOfProblems() async throws {
        library.open(hit)
        let told = Told()
        withObservationTracking {
            _ = library.luaProblem(kick)
        } onChange: {
            told.yes = true
        }
        try rename(hit, "Hit")
        #expect(!told.yes)
    }
}

private final class Told: @unchecked Sendable {
    var yes = false
}
