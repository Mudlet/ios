import Testing

@testable import MudletCore

// A trigger's pattern made from a line of the game's text: Android's TriggerFromLineTest
@Suite struct TriggerFromLineTests {
    private let hit = "You hit the goblin for 12 damage."

    private func with(_ line: TriggerFromLine, _ roles: [String: WordRole]) -> TriggerFromLine {
        let words = line.words
        return TriggerFromLine(line.line, roles: line.roles.enumerated().map { roles[words[$0.offset]] ?? $0.element }, wholeLine: line.wholeLine, wideCaptures: line.wideCaptures)!
    }

    private func whole(_ line: TriggerFromLine, _ wholeLine: Bool = true, wide: Bool = false) -> TriggerFromLine {
        TriggerFromLine(line.line, roles: line.roles, wholeLine: wholeLine, wideCaptures: wide)!
    }

    @Test func aLinesWordsAreItsLettersAndDigitsWithWhatJoinsThem() {
        #expect(TriggerFromLine(hit).words == ["You", "hit", "the", "goblin", "for", "12", "damage"])
        #expect(TriggerFromLine("The goblin's well-known über axe!").words == ["The", "goblin's", "well-known", "über", "axe"])
        #expect(TriggerFromLine("--- ***").words.isEmpty)
        #expect(TriggerFromLine("नमस्ते goblin").words == ["नमस्ते", "goblin"], "vowel signs are marks within a word")
        #expect(TriggerFromLine("cafe\u{301} au lait").words == ["cafe\u{301}", "au", "lait"], "as is an accent decomposed")
        #expect(TriggerFromLine("I \u{2764}\u{FE0F} you").words == ["I", "you"], "a mark alone is no word")
        #expect(TriggerFromLine("من می\u{200C}خواهم بروم").words == ["من", "می\u{200C}خواهم", "بروم"], "a joiner within one")
        #expect(TriggerFromLine(hit, roles: [.fixed]) == nil, "a role for each word")
    }

    @Test func aTapGivesAWordItsNextRoleAndTheThirdBringsItBack() {
        let line = TriggerFromLine(hit)
        let once = line.withNextRole(3)
        #expect(once.roles[3] == .capture)
        #expect(once.withNextRole(3).roles[3] == .optional)
        #expect(once.withNextRole(3).withNextRole(3) == line)
        #expect(line.withNextRole(7) == line, "a word the line does not have changes nothing")
        #expect(WordRole.capture.shows("goblin") == "(goblin)")
        #expect(WordRole.optional.shows("the") == "the?")
    }

    @Test func aLineOfFixedWordsIsASubstringOrAnExactMatch() {
        let line = TriggerFromLine("  \(hit) ")
        #expect(line.pattern == TriggerPattern(hit, .substring))
        #expect(whole(line).pattern == TriggerPattern("  \(hit) ", .exact))
        #expect(line.captures("Ouch! \(hit) Again.") == [])
        #expect(whole(line).captures("Ouch!   \(hit) ") == nil)
        #expect(whole(line).captures("  \(hit) ") == [])
    }

    @Test func aCapturedWordIsARegexGroupOfItsKind() {
        let line = with(TriggerFromLine(hit), ["goblin": .capture, "12": .capture])
        #expect(line.pattern == TriggerPattern(#"You hit the (\w+) for (\d+) damage\."#, .regex))
        #expect(line.captures(hit) == ["goblin", "12"])
        #expect(line.captures("> You hit the orc for 7 damage. Wow") == ["orc", "7"])
        #expect(line.captures("You hit the cave troll for 7 damage.") == nil)
        #expect(whole(line).pattern.text == #"^You hit the (\w+) for (\d+) damage\.$"#)
        #expect(whole(line).captures("> \(hit)") == nil)
        let wide = whole(line, false, wide: true)
        #expect(wide.pattern.text == #"You hit the (.+) for (.+) damage\."#)
        #expect(wide.captures("You hit the cave troll for 7 damage.") == ["cave troll", "7"])
        #expect(with(TriggerFromLine("The goblin's axe"), ["goblin's": .capture]).pattern.text == #"The (\S+) axe"#)
        let keycap = with(TriggerFromLine("You find 1\u{FE0F}\u{20E3} coin"), ["1\u{FE0F}\u{20E3}": .capture])
        #expect(keycap.pattern.text == #"You find (\S+) coin"#, "its marks are no digits")
        #expect(keycap.captures("You find 1\u{FE0F}\u{20E3} coin") == ["1\u{FE0F}\u{20E3}"])
    }

    @Test func anOptionalWordGoesWithTheGapBesideIt() {
        let line = with(TriggerFromLine(hit), ["the": .optional])
        #expect(line.pattern.text == #"You hit(?: the)? goblin for 12 damage\."#)
        #expect(line.captures("You hit goblin for 12 damage.") == [])
        #expect(line.captures(hit) == [])
        let first = with(TriggerFromLine("Suddenly, you see a goblin"), ["Suddenly": .optional, "you": .optional, "goblin": .capture])
        #expect(first.pattern.text == #"(?:Suddenly, )?(?:you )?see a (\w+)"#)
        #expect(first.captures("see a orc") == ["orc"])
        #expect(first.captures("you see a orc") == ["orc"])
        let last = with(TriggerFromLine("(A goblin arrives) now."), ["now": .optional])
        #expect(last.pattern.text == #"\(A goblin arrives\)(?: now)?\."#)
        #expect(last.captures("(A goblin arrives).") == [])
    }

    @Test func whatIsBetweenTheWordsIsTakenAsItIs() {
        #expect(regexLiteral(#"[HP: 100/200] $5.00 a+b (x) {y} ^z |w \v ?u *t"#) == #"\[HP: 100/200\] \$5\.00 a\+b \(x\) \{y\} \^z \|w \\v \?u \*t"#)
        let prompt = with(TriggerFromLine("[HP: 100/200]"), ["100": .capture])
        #expect(prompt.pattern.text == #"\[HP: (\d+)/200\]"#)
        #expect(prompt.captures("[HP: 57/200] >") == ["57"])
    }

    @Test func aLineOfOnlyOptionalWordsMakesNoTrigger() {
        #expect(TriggerFromLine(hit).usable)
        #expect(TriggerFromLine("***").usable, "a line of no words is matched as it is")
        #expect(!TriggerFromLine("   ").usable)
        #expect(TriggerFromLine("Hello there", roles: [.optional, .optional])?.usable == false)
        #expect(TriggerFromLine("Hello there", roles: [.optional, .capture])?.usable == true)
    }

    @Test func theTriggerIsNamedAfterTheLine() {
        #expect(TriggerFromLine("  \(hit) ").name == hit)
        #expect(TriggerFromLine(String(repeating: "x", count: 100)).name.count == TriggerFromLine.nameLength)
    }

    @Test func howManyLinesItMatchesIsWhatCapturesSays() {
        let lines = ["You have 12 gold.", "You have 7 gold.", "You have no gold.", "", "you have 3 gold."]
        var counted = TriggerFromLine("You have 12 gold.")
        #expect(counted.matches(lines) == lines.count { counted.captures($0) != nil })
        counted = counted.withNextRole(2)
        #expect(counted.pattern.type == .regex)
        #expect(counted.matches(lines) == 2)
        #expect(counted.matches(lines) == lines.count { counted.captures($0) != nil })
        var exact = TriggerFromLine("You have 12 gold.")
        exact.wholeLine = true
        #expect(exact.matches(lines) == lines.count { exact.captures($0) != nil })
        #expect(TriggerFromLine("").matches(lines) == lines.count { TriggerFromLine("").captures($0) != nil })
    }
}
