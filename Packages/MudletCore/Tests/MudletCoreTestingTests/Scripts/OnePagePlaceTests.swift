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
        place.foldHidden(in: library)
        #expect(place.unfolded == hit)
        #expect(place.target == hit)
        #expect(library.item(hit)?.name == "Hit")
        #expect(library.notices.contains { if case .refused = $0 { true } else { false } }, "and says why")
        // Neither folding it, unfolding another nor coming back to the page loses it
        place.fold(in: library)
        #expect(place.unfolded == hit)
        place.unfold(kick, in: library)
        #expect(place.unfolded == hit)
        #expect(place.target == hit)
        place.reopen(in: library)
        #expect(place.unfolded == hit)
        place.discard(in: library)
        #expect(place.unfolded == nil)
        #expect(library.item(hit) == nil)
    }

    @Test func anItemFoundDeletedAsItFoldsKeepsWhatWasTyped() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        try engine.deleteScriptItem(.trigger, item: hit.id)
        place.fold(in: library)
        #expect(place.unfolded == hit)
        #expect(library.drafts[hit]?.name == "Hit")
    }

    @Test func aDraftOfAnItemDeletedWhileFoldedOrWithTheLibraryClosedStillUnfolds() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        try engine.deleteScriptItem(.trigger, item: hit.id)
        // Its row still shows until the triggers are listed again
        var again = OnePagePlace()
        again.unfold(hit, in: library)
        #expect(again.unfolded == hit)

        library.close()
        library.ask(.trigger)
        var reopened = OnePagePlace()
        reopened.unfoldGone(in: library)
        #expect(reopened.unfolded == hit)
        #expect(library.item(hit)?.name == "Hit")
        reopened.discard(in: library)
        #expect(reopened.unfolded == nil)
        #expect(library.goneWithDraft == nil)
    }

    @Test func whatWasTypedInAnItemGoesWithTheFolderThePlayerDeletes() throws {
        var place = OnePagePlace()
        place.unfold(hit, in: library)
        try rename(hit, "Hit")
        library.deleteLater(combat, name: "Combat")
        place.foldHidden(in: library)
        #expect(library.goneWithDraft == nil, "it can be undone")
        library.commitDelete(combat)
        #expect(library.goneWithDraft == nil)
        #expect(library.drafts.isEmpty)
    }

    @Test func onlyWhatIsNotTypedReplacesTheLua() throws {
        library.open(hit)
        let first = try #require(library.item(hit))
        var draft = first
        draft.script = "send('hit')"
        library.edit(draft)
        library.apply(hit)
        library.enable(hit, false)
        #expect(library.luaReplaced[hit] == nil, "typed, applied and read again")
        library.undo(first)
        #expect(library.luaReplaced[hit] == 1)
        library.edit(draft)
        library.discard(hit)
        #expect(library.luaReplaced[hit] == 2)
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
