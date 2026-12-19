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
}
