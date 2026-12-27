import MudletCore
import MudletCoreTesting
import Testing

// The script library's model over the fake engine: lists, drafts, apply with its Lua check and Undo, add, move,
// switch and delete with Undo
@MainActor @Suite struct ScriptLibraryTests {
    let engine = FakeEngine()
    let library: ScriptLibrary
    let combat: Int
    let hit: Int

    init() {
        combat = engine.scripts.put(ScriptItem(id: 0, name: "Combat", folder: true, details: .trigger(.init())))
        hit = engine.scripts.put(
            ScriptItem(id: 0, parent: combat, name: "You hit", script: "echo('hit')", details: .trigger(.init(patterns: [TriggerPattern("You hit", .startOfLine)]))))
        library = ScriptLibrary(engine: engine)
    }

    private var hitKey: ScriptItemKey { ScriptItemKey(.trigger, hit) }

    @Test func aKindIsListedWhenAskedFor() {
        #expect(library.lists[.trigger] == nil)
        library.ask(.trigger)
        #expect(library.lists[.trigger]?.map(\.name) == ["Combat", "You hit"])
        #expect(library.lists[.trigger]?.last?.summary == "You hit")
    }

    @Test func anItemOpensWithItsFieldsOrSaysWhyNot() {
        library.open(hitKey)
        #expect(library.saved[hitKey]?.script == "echo('hit')")
        let gone = ScriptItemKey(.trigger, 99)
        library.open(gone)
        #expect(library.saved[gone] == nil)
        #expect(library.unopened[gone] == "no trigger with the id 99")
    }

    @Test func aDraftIsKeptUntilAppliedAndGoesWhenItMatchesWhatIsSaved() {
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.name = "Hit"
        library.edit(draft)
        #expect(library.drafts[hitKey]?.name == "Hit")
        draft.name = "You hit"
        library.edit(draft)
        #expect(library.drafts[hitKey] == nil, "changed back, it is no draft")
    }

    @Test func applySavesTheDraftAndOffersUndo() {
        library.ask(.trigger)
        library.open(hitKey)
        let before = library.saved[hitKey]!
        var draft = before
        draft.name = "  Hit  "
        library.edit(draft)
        #expect(library.apply(hitKey))
        #expect(library.drafts[hitKey] == nil)
        #expect(library.saved[hitKey]?.name == "Hit", "as the engine keeps it")
        #expect(library.lists[.trigger]?.last?.name == "Hit", "and lists it")
        guard case .applied(let item, let previous, _) = library.notices.last else {
            Issue.record("no Undo offered")
            return
        }
        #expect(item.name == "Hit")
        library.undo(previous)
        #expect(library.saved[hitKey]?.name == "You hit")
        #expect(!library.apply(hitKey), "nothing to apply")
    }

    @Test func anUndoTakesBackOnlyWhatWasAppliedFromWhatWasTypedSince() throws {
        library.open(hitKey)
        let before = try #require(library.saved[hitKey])
        var draft = before
        draft.script = "send('hit')"
        if case .trigger(var trigger) = draft.details {
            trigger.patterns = [TriggerPattern("You hit", .substring)]
            draft.details = .trigger(trigger)
        }
        library.edit(draft)
        library.apply(hitKey)
        draft = try #require(library.saved[hitKey])
        draft.name = "Hit"
        if case .trigger(var trigger) = draft.details {
            trigger.matchAll = true
            draft.details = .trigger(trigger)
        }
        library.edit(draft)
        library.undo(before)
        let now = try #require(library.drafts[hitKey])
        #expect(now.name == "Hit")
        #expect(now.script == before.script)
        guard case .trigger(let trigger) = now.details, case .trigger(let first) = before.details else {
            Issue.record("no trigger")
            return
        }
        #expect(trigger.matchAll)
        #expect(trigger.patterns == first.patterns)
    }

    @Test func aDraftPutOnTheItemUndoneKeepsWhatOnlyTheEngineSays() {
        func timer(_ command: String, _ time: Int) -> ScriptItem {
            ScriptItem(id: 1, details: .timer(.init(command: command, time: time, offset: true)))
        }
        #expect(timer("b", 5).rebased(from: timer("b", 1), to: timer("a", 1)) == timer("a", 5))

        func key(_ command: String, _ key: Int, _ name: String, _ modifiers: Int = 0) -> ScriptItem {
            ScriptItem(id: 1, details: .key(.init(command: command, key: key, modifiers: modifiers, keyName: name)))
        }
        let alt = KeyModifier.alt.rawValue
        #expect(key("b", 7, "F7", alt).rebased(from: key("b", 7, "F7"), to: key("a", 7, "F7")) == key("a", 7, "F7", alt))
        #expect(key("b", 7, "F7", alt).rebased(from: key("b", 7, "F7"), to: key("b", 9, "F9")) == key("b", 9, "F9", alt))
    }

    @Test func luaThatDoesNotCompileIsSavedAndSaysWhereUntilChanged() {
        engine.scripts.luaCheck = { $0.contains("end end") ? LuaProblem(line: 2, message: "'<eof>' expected near 'end'") : nil }
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.script = "if x then\nend end"
        library.edit(draft)
        library.apply(hitKey)
        #expect(library.saved[hitKey]?.script == "if x then\nend end", "saved all the same, as the desktop does")
        #expect(library.saved[hitKey]?.error.hasSuffix(":2: '<eof>' expected near 'end'") == true)
        #expect(library.problemButLua(hitKey) == nil, "said once, by luaProblem")
        #expect(library.luaProblem(hitKey) == LuaProblem(line: 2, message: "'<eof>' expected near 'end'"))
        draft.script = "if x then\nend"
        library.edit(draft)
        #expect(library.luaProblem(hitKey) == nil, "the code it was about is gone")
        library.apply(hitKey)
        #expect(library.luaProblem(hitKey) == nil)
        #expect(library.saved[hitKey]?.error == "")
    }

    @Test func aRefusedApplyKeepsTheDraftAndSaysWhy() throws {
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.name = "Hit"
        library.edit(draft)
        try engine.deleteScriptItem(.trigger, item: hit)
        #expect(!library.apply(hitKey))
        #expect(library.drafts[hitKey]?.name == "Hit")
        #expect(library.notices.last == .refused(EngineRefusal("no trigger with the id \(hit)")))
    }

    @Test func aNewItemGoesLastInItsFolderAndOpens() {
        library.ask(.trigger)
        let key = library.add(.trigger, parent: combat, folder: false, name: "Flee")
        #expect(library.lists[.trigger]?.map(\.name) == ["Combat", "You hit", "Flee"])
        #expect(key.flatMap { library.saved[$0]?.name } == "Flee")
        #expect(library.notices.last == key.map { .added($0, folder: false) })
        #expect(library.add(.trigger, parent: hit, folder: false, name: "x") == nil, "not inside an item that is no folder")
    }

    @Test func aNewTimerStartsOffAsOnTheDesktop() {
        let key = library.add(.timer, parent: 0, folder: false, name: "tick")!
        #expect(library.lists[.timer]?.first?.rowStatus(children: 0) == .off)
        library.enable(key, true)
        #expect(library.lists[.timer]?.first?.rowStatus(children: 0) == nil)
    }

    @Test func switchingAnItemOnFromItsPageSavesWhatItShowsAndOffDoesNot() throws {
        library.ask(.trigger)
        library.open(hitKey)
        var draft = try #require(library.item(hitKey))
        draft.name = "Hit"
        library.edit(draft)
        library.enableAsShown(hitKey, false)
        #expect(library.saved[hitKey]?.name == "You hit")
        #expect(library.saved[hitKey]?.enabled == false)
        #expect(library.drafts[hitKey]?.name == "Hit")
        library.enableAsShown(hitKey, true)
        #expect(library.saved[hitKey]?.name == "Hit")
        #expect(library.saved[hitKey]?.enabled == true)
        #expect(library.drafts[hitKey] == nil)
        guard case .applied(_, let previous, _) = library.notices.last else {
            Issue.record("no Undo offered")
            return
        }
        library.undo(previous)
        #expect(library.saved[hitKey]?.name == "You hit")
        #expect(library.saved[hitKey]?.enabled == false, "one Undo for the one tap")
        // An apply refused since leaves that Undo, and what it takes back
        library.edit(draft)
        library.enableAsShown(hitKey, true)
        engine.scripts.refusesEdits = "it would call itself"
        draft.name = "Hit again"
        library.edit(draft)
        #expect(!library.apply(hitKey))
        engine.scripts.refusesEdits = nil
        library.undo(previous)
        #expect(library.saved[hitKey]?.enabled == false)
        library.discard(hitKey)
        // An Undo refused leaves the item on
        library.edit(draft)
        library.enableAsShown(hitKey, true)
        engine.scripts.refusesEdits = "it would call itself"
        library.undo(previous)
        #expect(library.saved[hitKey]?.name == "Hit again")
        #expect(library.saved[hitKey]?.enabled == true)
        engine.scripts.refusesEdits = nil
        // One the game's Lua switched on before the tap stays on
        library.enable(hitKey, false)
        draft.name = "Hit"
        library.edit(draft)
        try engine.enableScriptItem(.trigger, item: hitKey.id, enabled: true)
        library.enableAsShown(hitKey, true)
        library.undo(previous)
        #expect(library.saved[hitKey]?.enabled == true)
        library.enable(hitKey, false)
        draft.name = "Hit"
        // Switched by the player since, it stays as they have it
        library.edit(draft)
        library.enableAsShown(hitKey, true)
        library.enable(hitKey, true)
        library.undo(previous)
        #expect(library.saved[hitKey]?.enabled == true)
    }

    @Test func switchingAFolderOffIdlesWhatIsInIt() {
        library.ask(.trigger)
        library.enable(ScriptItemKey(.trigger, combat), false)
        #expect(library.lists[.trigger]?.last?.rowStatus(children: 0) == .idle)
    }

    @Test func aMoveSaysWhereItWent() {
        library.ask(.trigger)
        library.move(hitKey, into: 0)
        #expect(library.lists[.trigger]?.map(\.parent) == [0, 0])
        #expect(library.notices.last == .moved(name: "You hit", into: nil))
        library.move(hitKey, into: combat)
        #expect(library.notices.last == .moved(name: "You hit", into: "Combat"))
        library.move(ScriptItemKey(.trigger, combat), into: hit)
        guard case .refused = library.notices.last else {
            Issue.record("a folder went into what is in it")
            return
        }
    }

    // Combat with "You hit" in it, then "kick", then "Greet"
    private func three() -> (combat: ScriptItemKey, kick: ScriptItemKey, greet: ScriptItemKey) {
        let kick = engine.scripts.put(ScriptItem(id: 0, name: "kick", details: .trigger(.init())))
        let greet = engine.scripts.put(ScriptItem(id: 0, name: "Greet", details: .trigger(.init())))
        library.ask(.trigger)
        return (ScriptItemKey(.trigger, combat), ScriptItemKey(.trigger, kick), ScriptItemKey(.trigger, greet))
    }

    private var atTop: [String]? { library.lists[.trigger]?.children(of: 0).map(\.name) }

    @Test func aStepSaysTheItemsPlace() {
        let (_, kick, _) = three()
        #expect(library.canStep(kick, up: true))
        #expect(library.step(kick, up: true))
        #expect(atTop == ["kick", "Combat", "Greet"])
        #expect(library.notices == [.moved(name: "kick", into: nil, place: ScriptPlace(1, of: 3))])
        #expect(!library.canStep(kick, up: true), "already first")
        #expect(!library.step(kick, up: true))
        #expect(library.step(kick, up: false))
        #expect(atTop == ["Combat", "kick", "Greet"], "past a folder and what is in it")
        #expect(
            library.notices == [.moved(name: "kick", into: nil, place: ScriptPlace(2, of: 3))],
            "the next step's place takes the turn of the last one's")
        #expect(!library.step(hitKey, up: false), "alone in its folder")
        library.move(kick, into: combat)
        #expect(library.step(kick, up: true))
        #expect(library.notices == [.moved(name: "kick", into: "Combat", place: ScriptPlace(1, of: 2))])
    }

    @Test func aStepOverItemsAloneCountsItemsAlone() {
        let (combat, kick, _) = three()
        #expect(!library.canStep(kick, up: true, alike: true))
        #expect(!library.canStep(combat, up: false, alike: true))
        #expect(library.step(kick, up: false, alike: true))
        #expect(library.notices == [.moved(name: "kick", into: nil, place: ScriptPlace(2, of: 2))])
    }

    @Test func aStepGoesPastADeletedItemWhoseUndoIsOfferedAndDoesNotCountIt() {
        let (combat, kick, greet) = three()
        library.deleteLater(greet, name: "Greet")
        #expect(!library.canStep(kick, up: false), "only a hidden one is under it")
        library.keep(greet)
        library.deleteLater(kick, name: "kick")
        #expect(library.step(combat, up: false))
        #expect(library.notices.last == .moved(name: "Combat", into: nil, place: ScriptPlace(2, of: 2)))
        library.keep(kick)
        #expect(atTop == ["kick", "Greet", "Combat"])
    }

    @Test func aStepGoesByTheItemsThereNow() {
        let (combat, kick, greet) = three()
        // As a script may, since the library last listed them
        try? engine.moveScriptItem(.trigger, item: greet.id, parent: 0, position: 0)
        #expect(library.step(kick, up: true))
        #expect(atTop == ["Greet", "kick", "Combat"])
        try? engine.deleteScriptItem(.trigger, item: combat.id)
        #expect(library.canStep(kick, up: false), "as it was listed")
        #expect(!library.step(kick, up: false))
        #expect(atTop == ["Greet", "kick"], "which it then shows")
    }

    @Test func aModulesFolderIsNeitherSteppedNorMoved() {
        let (combat, kick, _) = three()
        engine.scripts.pinned = [combat]
        library.ask(.trigger)
        #expect(library.lists[.trigger]?.first?.pinned == true)
        #expect(!library.canStep(combat, up: false))
        #expect(!library.canStep(kick, up: true), "nor is it stepped over at the top, where Mudlet puts it last")
        library.move(combat, into: 0)
        #expect(library.notices == [.refused(EngineRefusal("a module's own folder stays"))])
    }

    @Test func aDeleteHidesTheItemUntilItsUndoGoes() {
        library.ask(.trigger)
        library.deleteLater(ScriptItemKey(.trigger, combat), name: "Combat")
        #expect(library.lists[.trigger] == [], "with what is in it")
        library.keep(ScriptItemKey(.trigger, combat))
        #expect(library.lists[.trigger]?.count == 2)
        library.deleteLater(hitKey, name: "You hit")
        library.commitDeletes()
        #expect(library.deleting.isEmpty)
        #expect(library.lists[.trigger]?.map(\.name) == ["Combat"])
        #expect(engine.scripts.items[.trigger]?.count == 1)
    }

    @Test func aDeletesUndoGivesBackWhatWasNotApplied() {
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.script = "echo('hit harder')"
        library.edit(draft)
        library.deleteLater(hitKey, name: "You hit")
        library.keep(hitKey)
        #expect(library.drafts[hitKey] == draft)
        library.deleteLater(hitKey, name: "You hit")
        library.commitDelete(hitKey)
        #expect(library.drafts[hitKey] == nil)
    }

    @Test func aDeleteTakesAwayTheUndoOfItsLastApply() {
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.name = "Hit"
        library.edit(draft)
        library.apply(hitKey)
        library.deleteLater(hitKey, name: "Hit")
        #expect(library.notices == [.deleted(hitKey, name: "Hit")])
    }

    @Test func aDeleteDoneTakesItsUndoAway() {
        library.ask(.trigger)
        library.deleteLater(hitKey, name: "You hit")
        library.commitDelete(hitKey)
        #expect(library.notices.isEmpty)
    }

    @Test func closingTakesAwayWhatWasToBeSaidWhileOpen() {
        library.ask(.trigger)
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.name = "Hit"
        library.edit(draft)
        library.apply(hitKey)
        library.deleteLater(ScriptItemKey(.trigger, combat), name: "Combat")
        library.close()
        #expect(library.notices.isEmpty, "an Undo would put back what is gone, or an old version")
        #expect(library.deleting.isEmpty)
        #expect(engine.scripts.items[.trigger]?.isEmpty == true)
    }

    @Test func closingKeepsWhatTheEngineRefused() throws {
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.name = "Hit"
        library.edit(draft)
        try engine.deleteScriptItem(.trigger, item: hit)
        library.apply(hitKey)
        library.close()
        #expect(library.notices == [.refused(EngineRefusal("no trigger with the id \(hit)"))])
    }

    @Test func anItemIsInItsFolderAndInTheFoldersThatHoldIt() {
        let inner = engine.scripts.put(ScriptItem(id: 0, parent: hit, name: "Inner", details: .trigger(.init())))
        library.ask(.trigger)
        let combatKey = ScriptItemKey(.trigger, combat)
        #expect(library.isIn(combatKey, combatKey))
        #expect(library.isIn(hitKey, combatKey))
        #expect(library.isIn(ScriptItemKey(.trigger, inner), combatKey), "in a folder within it")
        #expect(!library.isIn(combatKey, hitKey), "the folder an item is in is not in the item")
        #expect(!library.isIn(ScriptItemKey(.alias, hit), combatKey), "another kind's")
    }

    @Test func whatIsWrongWithAnItemsLuaIsSaidOnce() throws {
        let error = "Lua syntax error:[string \"Script: a \"]: b\"]:5: '=' expected near 'end'"
        let key = ScriptItemKey(
            .script,
            engine.scripts.put(ScriptItem(id: 0, name: "a", error: error, script: "one\ntwo", details: .script(.init()))))
        library.open(key)
        #expect(library.luaProblem(key) == LuaProblem(line: 5, message: "'=' expected near 'end'"), "though never applied")
        #expect(library.problemButLua(key) == nil)
        var draft = try #require(library.item(key))
        draft.name = "b"
        library.edit(draft)
        #expect(library.luaProblem(key)?.line == 5)
        draft.script = "one"
        library.edit(draft)
        #expect(library.luaProblem(key) == nil, "the code it was about is gone")
        #expect(library.problemButLua(key) == nil, "nor is it said in Mudlet's words")
    }

    @Test func anEndTooManyIsSaidWhereItIs() throws {
        engine.scripts.luaCheck = { _ in LuaProblem(line: 4, message: "'<eof>' expected near 'end'") }
        let key = ScriptItemKey(
            .trigger,
            engine.scripts.put(
                ScriptItem(
                    id: 0, name: "a", error: "Lua syntax error:[string \"Trigger: a\"]:5: '<eof>' expected near 'end'",
                    script: "if a then\n b()\nend\nend\nsend('x')", details: .trigger(.init()))))
        library.ask(.trigger)
        #expect(library.savedLuaProblem(key)?.line == 4, "in its row, though it was never opened")
        library.open(key)
        #expect(library.luaProblem(key)?.line == 4)
        var draft = try #require(library.item(key))
        draft.script = ""
        library.edit(draft)
        #expect(library.luaProblem(key) == nil)
        #expect(library.savedLuaProblem(key)?.line == 4, "in its row, as what is saved has it still")
        library.discard(key)
        #expect(library.luaProblem(key)?.line == 4, "as the code it is about is back")
    }

    @Test func aListWhoseItemIsRefusedStillEnds() throws {
        engine.scripts.luaCheck = { $0 == "end" ? LuaProblem(line: 1, message: "unexpected symbol") : nil }
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("end")])
        engine.scripts.refusesFields = "no such item"
        library.ask(.trigger)
        #expect(library.unopened[hitKey] == "no such item")
        #expect(library.isListed(hitKey))
    }

    @Test func luaThatAScriptMendedIsNoLongerWrongOnceListed() throws {
        engine.scripts.luaCheck = { $0 == "end" ? LuaProblem(line: 1, message: "unexpected symbol") : nil }
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("end")])
        library.open(hitKey)
        #expect(library.luaProblem(hitKey)?.line == 1)
        library.ask(.trigger)
        #expect(library.luaProblem(hitKey)?.line == 1)
        // One that Apply found gives way to a script's too
        var draft = try #require(library.item(hitKey))
        draft.name = "Hit"
        library.edit(draft)
        library.apply(hitKey)
        engine.scripts.luaCheck = { $0 == "one end" ? LuaProblem(line: 7, message: "unexpected symbol") : nil }
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("one end")])
        library.ask(.trigger)
        #expect(library.luaProblem(hitKey)?.line == 7)
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("send('x')")])
        library.ask(.trigger)
        #expect(library.luaProblem(hitKey) == nil)
    }

    // The draft begun before the script's change or after it
    @Test(arguments: [true, false])
    func anUndoAfterAScriptChangedTheItemKeepsNoneOfWhatItUndoes(draftFirst: Bool) throws {
        engine.scripts.luaCheck = { $0 == "end" ? LuaProblem(line: 1, message: "unexpected symbol") : nil }
        library.open(hitKey)
        let before = try #require(library.item(hitKey)).script
        func change(_ change: (inout ScriptItem) -> Void) throws {
            var draft = try #require(library.item(hitKey))
            change(&draft)
            library.edit(draft)
        }
        try change { $0.script = "end" }
        library.apply(hitKey)
        guard case .applied(_, let previous, _) = library.notices.last else {
            Issue.record("no Undo offered")
            return
        }
        if draftFirst { try change { $0.name = "Hit" } }
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("send('x')")])
        library.ask(.trigger)
        if !draftFirst { try change { $0.name = "Hit" } }
        library.undo(previous)
        #expect(library.item(hitKey)?.name == "Hit")
        #expect(library.item(hitKey)?.script == before)
    }

    @Test func whatElseIsWrongWithAnItemIsSaidAsMudletSaysIt() {
        let error = "error: this trigger has no patterns defined"
        let key = ScriptItemKey(
            .trigger, engine.scripts.put(ScriptItem(id: 0, name: "a", error: error, details: .trigger(.init()))))
        library.open(key)
        #expect(library.luaProblem(key) == nil)
        #expect(library.problemButLua(key) == error)
        #expect(LuaProblem(error: "Lua error:not enough memory") == nil)
        #expect(LuaProblem(error: "") == nil)
    }

    @Test func anApplysNoticeSaysWhatWasWrongWithItsLuaThen() {
        engine.scripts.luaCheck = { $0.hasSuffix("(") ? LuaProblem(line: 1, message: "unexpected symbol near <eof>") : nil }
        library.open(hitKey)
        var draft = library.saved[hitKey]!
        draft.script = "echo("
        library.edit(draft)
        library.apply(hitKey)
        draft = library.saved[hitKey]!
        draft.script = "echo('fixed')"
        library.edit(draft)
        guard case .applied(_, _, let problem) = library.notices.last else {
            Issue.record("no notice of the apply")
            return
        }
        #expect(problem == LuaProblem(line: 1, message: "unexpected symbol near <eof>"), "though the draft changed since")
    }

    @Test func aDeleteRefusedAsTheLibraryClosesIsStillSaid() throws {
        library.ask(.trigger)
        library.deleteLater(hitKey, name: "You hit")
        try engine.deleteScriptItem(.trigger, item: hit)
        library.close()
        #expect(library.notices == [.refused(EngineRefusal("no trigger with the id \(hit)"))])
    }

    @Test func noticesAreTakenOffOnceShown() {
        library.ask(.trigger)
        library.move(hitKey, into: 0)
        let notice = library.notices[0]
        library.shown(notice)
        #expect(library.notices.isEmpty)
    }

    @Test func aDraftChangesTheLuaOnlyWhereItsLuaDiffers() throws {
        library.open(hitKey)
        #expect(!library.changesLua(hitKey))
        var draft = try #require(library.item(hitKey))
        draft.name = "Hit"
        library.edit(draft)
        #expect(!library.changesLua(hitKey))
        try engine.editScriptItem(.trigger, item: hit, fields: ["script": .string("one\ntwo")])
        library.open(hitKey)
        #expect(library.changesLua(hitKey), "the draft keeps the Lua it began with")
    }

    @Test func theEnginesSearchIsKeptWithWhatItWasAsked() {
        library.ask(.trigger)
        library.search("hit", options: .init())
        let found = searchScripts("hit", lists: library.lists, found: library.found)
        #expect(found.map(\.item.name) == ["You hit"])
        #expect(found[0].places.map(\.field) == [.lua], "its Lua, not its name, which its row shows")
    }

    @Test func aTriggerMadeFromALineGoesLastThoughTheTriggersWereNeverListed() {
        library.addTrigger(name: "You hit the goblin", pattern: TriggerPattern("You hit the goblin", .substring))
        let top = engine.scripts.items[.trigger]?.filter { $0.parent == 0 }.map(\.name)
        #expect(top == ["Combat", "You hit the goblin"])
    }

    @Test func aTriggerMadeFromALineRunsAtOnceWithItsPattern() {
        library.ask(.trigger)
        let pattern = TriggerPattern(#"You hit the (\w+)"#, .regex)
        guard let key = library.addTrigger(name: "You hit the goblin", pattern: pattern) else {
            Issue.record("not made")
            return
        }
        guard case .trigger(let trigger) = library.saved[key]?.details else {
            Issue.record("not a trigger")
            return
        }
        #expect(trigger.patterns == [pattern])
        #expect(library.lists[.trigger]?.last?.name == "You hit the goblin")
        #expect(library.lists[.trigger]?.last?.parent == 0, "last at the top level")
        #expect(library.notices.last == .added(key, folder: false))
    }
}
