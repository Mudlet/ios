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
            RecipeCard.when(trigger(["a", "b"])) == [
                .pattern(.init("a", .substring)), .pattern(.init("b", .substring)),
            ])
        #expect(
            RecipeCard.when(trigger(["a", "b", "c", "d"]))
                == [.pattern(.init("a", .substring)), .pattern(.init("b", .substring)), .morePatterns(2)])
        #expect(RecipeCard.when(trigger([])) == [.nothing])
    }

    @Test func aTriggerThatNeedsAllItsPatternsSaysSo() {
        let two = [TriggerPattern("a", .substring), TriggerPattern("b", .substring)]
        #expect(
            RecipeCard.when(item(.trigger(.init(patterns: two, lineDelta: 0))))
                == [.all, .pattern(two[0]), .pattern(two[1])])
        #expect(RecipeCard.when(item(.trigger(.init(patterns: [two[0]], lineDelta: 0)))) == [.pattern(two[0])])
    }

    @Test func anAliasSaysWhatItMatches() {
        #expect(RecipeCard.when(item(.alias(.init(pattern: "^k (.+)$")))) == [.alias("^k (.+)$")])
        #expect(RecipeCard.when(item(.alias(.init()))) == [.nothing])
    }

    @Test func aScriptRunsOnItsEventsOrAsTheProfileLoads() {
        #expect(
            RecipeCard.when(item(.script(.init(eventHandlers: ["a", "b"])))) == [.events(["a", "b"])])
        #expect(RecipeCard.when(item(.script(.init()))) == [.loading])
    }

    @Test func aTimerSaysItsTimeAsTheDesktopEditorWritesIt() {
        #expect(
            RecipeCard.when(item(.timer(.init(time: 3_690_500)))) == [.timer("01:01:30.500", offset: false)])
        #expect(RecipeCard.when(item(.timer(.init(offset: true)))) == [.timer("00:00:00.000", offset: true)])
    }

    @Test func aKeyAndAButtonSayHowTheyArePressed() {
        let key = ScriptItemDetails.Key(key: 0x41, modifiers: 0x0400_0000)
        #expect(RecipeCard.when(item(.key(key))) == [.key(key)])
        #expect(RecipeCard.when(item(.button(.init()))) == [.click])
        #expect(RecipeCard.when(item(.button(.init(pushDown: true)))) == [.pushDown])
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
        let all = ScriptItemDetails.Trigger(
            patterns: [.init("a", .substring), .init("b", .substring)], lineDelta: 0, matchAll: true, filter: true)
        #expect(
            RecipeCard.options(item(.trigger(all)))
                == [.matchAll, .everyOccurrence, .onlyPassMatches])
        #expect(RecipeCard.options(item(.alias(.init()))).isEmpty)
    }

    @Test func aNewItemIsLedThroughItsPartsInOrder() {
        #expect(RecipePart.when.next == .then)
        #expect(RecipePart.then.next == .more)
        #expect(RecipePart.more.next == nil)
    }

    @Test func whatIsNotFilledInYetIsNothingYet() {
        #expect(RecipeCard.when(trigger([""])) == [.nothing])
        #expect(RecipeCard.when(trigger(["", "b"])) == [.pattern(.init("b", .substring))])
        let prompt = TriggerPattern("", .prompt)
        #expect(RecipeCard.when(item(.trigger(.init(patterns: [prompt])))) == [.pattern(prompt)])
        let anyColor = TriggerPattern("", .substring).with(type: .color)
        #expect(RecipeCard.when(item(.trigger(.init(patterns: [anyColor])))) == [.nothing])
        var red = ColorPattern.parse(anyColor.text)
        red.foreground = 1
        let redText = TriggerPattern(red.text, .color)
        #expect(RecipeCard.when(item(.trigger(.init(patterns: [redText])))) == [.pattern(redText)])
        #expect(RecipeCard.when(item(.script(.init(eventHandlers: [""])))) == [.loading])
        #expect(RecipeCard.when(item(.key(.init()))) == [.noKey])
        #expect(RecipeCard.when(item(.timer(.init()))) == [.noTime])
    }

    @Test func aTriggerThatOnlyHighlightsOrSoundsDoesSomething() {
        var details = ScriptItemDetails.Trigger()
        details.highlight = true
        #expect(RecipeCard.then(item(.trigger(details))) == [.highlight])
        details.sound = true
        #expect(RecipeCard.then(item(.trigger(details))) == [.highlight], "no file to play yet")
        details.soundFile = "eat.ogg"
        details.command = "eat"
        #expect(RecipeCard.then(item(.trigger(details))) == [.send("eat"), .highlight, .sound])
        details.fireLength = 5
        #expect(RecipeCard.options(item(.trigger(details))).contains(.keepFiring(5)))
    }

    @Test func aLongTextIsCutShort() {
        let long = String(repeating: "x", count: 5000)
        let cut = String(repeating: "x", count: 200) + "…"
        #expect(RecipeCard.code(item(.alias(.init()), script: long)).lines == [cut])
        #expect(RecipeCard.when(item(.alias(.init(pattern: long)))) == [.alias(cut)])
        #expect(RecipeCard.then(item(.alias(.init(command: long)))) == [.send(cut)])
    }
}
