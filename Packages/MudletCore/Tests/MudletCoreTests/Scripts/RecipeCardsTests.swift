import Testing

@testable import MudletCore

// What the Recipes design's cards say of an item: Android's whenLines and thenLines (ui/scripts/designs/Recipes.kt),
// which Android does not test
@Suite struct RecipeCardsTests {
    private func item(_ details: ScriptItemDetails, script: String = "") -> ScriptItem {
        ScriptItem(id: 1, script: script, details: details)
    }

    private func trigger(_ patterns: [String]) -> ScriptItem {
        item(.trigger(.init(patterns: patterns.map { TriggerPattern($0, .substring) })))
    }

    @Test func aTriggerShowsItsFirstPatternsAndCountsTheRest() {
        #expect(
            RecipeCard.when(trigger(["a", "b"]), summary: "") == [
                .pattern(.init("a", .substring)), .pattern(.init("b", .substring)),
            ])
        #expect(
            RecipeCard.when(trigger(["a", "b", "c", "d"]), summary: "")
                == [.pattern(.init("a", .substring)), .pattern(.init("b", .substring)), .morePatterns(2)])
        #expect(RecipeCard.when(trigger([]), summary: "") == [.nothing])
    }

    @Test func anAliasSaysWhatItMatches() {
        #expect(RecipeCard.when(item(.alias(.init(pattern: "^k (.+)$"))), summary: "") == [.alias("^k (.+)$")])
        #expect(RecipeCard.when(item(.alias(.init())), summary: "") == [.nothing])
    }

    @Test func aScriptRunsOnItsEventsOrAsTheProfileLoads() {
        #expect(
            RecipeCard.when(item(.script(.init(eventHandlers: ["a", "b"]))), summary: "") == [.events(["a", "b"])])
        #expect(RecipeCard.when(item(.script(.init())), summary: "") == [.loading])
    }

    @Test func aTimerSaysItsTimeAsTheEngineSummarisesIt() {
        #expect(
            RecipeCard.when(item(.timer(.init(time: 5000))), summary: "0:00:05") == [.timer("0:00:05", offset: false)])
        #expect(RecipeCard.when(item(.timer(.init(offset: true))), summary: "1s") == [.timer("1s", offset: true)])
    }

    @Test func aKeyAndAButtonSayHowTheyArePressed() {
        let key = ScriptItemDetails.Key(key: 0x41, modifiers: 0x0400_0000)
        #expect(RecipeCard.when(item(.key(key)), summary: "") == [.key(key)])
        #expect(RecipeCard.when(item(.button(.init())), summary: "") == [.click])
        #expect(RecipeCard.when(item(.button(.init(pushDown: true))), summary: "") == [.pushDown])
    }

    @Test func thenSaysWhatItSendsAndHowMuchLuaItRuns() {
        #expect(
            RecipeCard.then(item(.alias(.init(command: "kill rat")), script: "\n  send('x')\n  echo('y')\n\n")) == [
                .send("kill rat"), .lua(lines: 2),
            ])
        #expect(RecipeCard.then(item(.timer(.init(command: "look")))) == [.send("look")])
        #expect(RecipeCard.then(item(.script(.init()), script: "a = 1")) == [.lua(lines: 1)])
    }

    @Test func anItemThatDoesNothingSaysSo() {
        #expect(RecipeCard.then(item(.trigger(.init()), script: " \n\t")) == [.nothing])
    }

    @Test func aPushDownButtonAlsoSaysWhatItSendsOnRelease() {
        let pushed = ScriptItemDetails.Button(commandDown: "crouch", commandUp: "stand", pushDown: true)
        #expect(RecipeCard.then(item(.button(pushed))) == [.send("crouch"), .sendUp("stand")])
        let clicked = ScriptItemDetails.Button(commandDown: "crouch", commandUp: "stand", pushDown: false)
        #expect(
            RecipeCard.then(item(.button(clicked))) == [.send("crouch")],
            "a button that is only clicked sends no release")
        let silentRelease = ScriptItemDetails.Button(commandDown: "crouch", pushDown: true)
        #expect(RecipeCard.then(item(.button(silentRelease))) == [.send("crouch")])
        let releaseOnly = ScriptItemDetails.Button(commandUp: "stand", pushDown: true)
        #expect(RecipeCard.then(item(.button(releaseOnly))) == [.sendUp("stand")])
    }

    @Test func theOverviewShowsTheFirstLinesOfTheLuaAndCountsTheRest() {
        #expect(RecipeCard.code(item(.alias(.init()), script: " \n")).lines.isEmpty)
        let four = RecipeCard.code(item(.alias(.init()), script: "\na\n\nb\r\nc\n"))
        #expect(four.lines == ["a", "", "b", "c"])
        #expect(four.more == 0)
        let six = RecipeCard.code(item(.alias(.init()), script: "a\nb\nc\nd\ne\nf"))
        #expect(six.lines == ["a", "b", "c", "d"])
        #expect(six.more == 2)
    }

    @Test func aTriggersOverviewNamesTheOptionsThatAreOn() {
        #expect(RecipeCard.options(trigger(["a"])).isEmpty)
        #expect(RecipeCard.options(trigger(["a", "b"])) == [.matchAny])
        var all = ScriptItemDetails.Trigger(
            patterns: [.init("a", .substring), .init("b", .substring)], lineDelta: 0, matchAll: true, filter: true)
        all.highlight = true
        all.sound = true
        #expect(
            RecipeCard.options(item(.trigger(all)))
                == [.matchAll, .everyOccurrence, .onlyPassMatches, .highlight, .sound])
        #expect(RecipeCard.options(item(.alias(.init()))).isEmpty)
    }

    @Test func aNewItemIsLedThroughItsPartsInOrder() {
        #expect(RecipePart.when.next == .then)
        #expect(RecipePart.then.next == .more)
        #expect(RecipePart.more.next == nil)
    }
}
