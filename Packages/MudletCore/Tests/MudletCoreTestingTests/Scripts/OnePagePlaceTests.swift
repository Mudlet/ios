import MudletCore
import MudletCoreTesting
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
    }

    @Test func aHeadingTurnsWhatIsUnderItOffAndOn() {
        var place = OnePagePlace()
        place.toggle(combat)
        #expect(place.collapsed == [combat])
        place.toggle(combat)
        #expect(place.collapsed.isEmpty)
    }
}
