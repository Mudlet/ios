import Foundation
import Testing
@testable import MudletSuggest

// The CPU time this thread has run, as MudletCoreTests' threadSeconds(), which this target cannot see
private func threadSeconds() -> Double {
    var now = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &now)
    return Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
}

final class CommandSuggesterTests {
    let clock = TestClock(1_000_000_000)
    let day: Int64 = 24 * 60 * 60 * 1000

    private func suggester(_ config: CommandSuggester.Config = CommandSuggester.Config()) -> CommandSuggester {
        let clock = clock
        return CommandSuggester(config: config) { clock.now }
    }

    private func texts(_ s: CommandSuggester, _ input: String, cursor: Int? = nil) -> [String] {
        s.suggest(input, cursor: cursor).items.map(\.text)
    }

    private func send(_ s: CommandSuggester, _ commands: String...) {
        for command in commands {
            s.recordSent(command)
            clock.now += 1000
        }
    }

    @Test func historyIsFuzzyMatched() {
        let s = suggester()
        send(s, "get coins from corpse", "look", "say hello")
        #expect(texts(s, "gc").first == "get coins from corpse")
        #expect(!texts(s, "gc").contains("say hello"))
        #expect(texts(s, "lk") == ["look"])
    }

    @Test func aPrefixMatchOutranksAMoreFrequentFuzzyOne() {
        let s = suggester()
        for _ in 0..<20 { send(s, "get coins") }
        send(s, "gc on")
        #expect(texts(s, "gc").first == "gc on")
    }

    @Test func frecencyRanksFrequentAndRecentFirst() {
        let s = suggester()
        for _ in 0..<5 { send(s, "kill rat") }
        send(s, "kick door")
        // used more often
        #expect(texts(s, "ki") == ["kill rat", "kick door"])
        // after a month the five old uses weigh less than two new ones
        clock.now += 30 * day
        send(s, "kick door", "kick door")
        #expect(texts(s, "ki") == ["kick door", "kill rat"])
    }

    @Test func theSameCommandInAnotherCaseOrSpacingIsOneEntryShownAsLastTyped() {
        let s = suggester()
        send(s, "Kill  Rat", "kill rat ")
        #expect(s.historySize == 1)
        #expect(texts(s, "k") == ["kill rat"])
    }

    @Test func theInputItselfIsNotSuggested() {
        let s = suggester()
        send(s, "look", "look at sign")
        #expect(texts(s, "look") == ["look at sign"])
    }

    @Test func ghostTextOnlyForAPrefixExtensionAtTheEnd() {
        let s = suggester()
        send(s, "open door")
        #expect(s.suggest("op").ghost == "en door")
        // a fuzzy match is no extension
        #expect(s.suggest("od").ghost == nil)
        // the case differs, so appending would not give the suggestion
        #expect(s.suggest("Op").ghost == nil)
        // the cursor is not at the end
        #expect(s.suggest("op", cursor: 1).ghost == nil)
        #expect(s.suggest("").ghost == nil)
    }

    @Test func theNextCommandIsPredictedFromThePreviousOne() throws {
        let s = suggester()
        for _ in 0..<3 { send(s, "kill rat", "loot", "north") }
        send(s, "kill rat")
        let top = try #require(s.suggest("").items.first)
        #expect(top.text == "loot")
        #expect(top.source == .sequence)
        #expect(top.kind == .command)
    }

    @Test func aPredictionCarriesOverToAnotherTargetByTheFirstWord() throws {
        let s = suggester()
        send(s, "kill rat", "loot", "kill snake", "loot", "kill orc", "loot", "west", "east")
        send(s, "kill goblin")
        let top = try #require(s.suggest("").items.first)
        #expect(top.text == "loot")
        #expect(top.source == .sequence)
    }

    @Test func theNextCommandIsPredictedFromTheLastGameLine() throws {
        let s = suggester()
        send(s, "east", "north", "say hi", "look")
        s.observeLine("The door is closed.")
        send(s, "open door")
        s.observeLine("You are in a kitchen.")
        send(s, "west")
        s.observeLine("The door is closed.")
        let top = try #require(s.suggest("").items.first)
        #expect(top.text == "open door")
        #expect(top.source == .line)
    }

    @Test func lineAssociationsIgnoreNumbersAndNames() {
        let s = suggester()
        send(s, "look")
        s.observeLine("You see Ann wave at Bob.")
        send(s, "wave")
        s.observeLine("You see Cid wave at Dee.")
        #expect(s.suggest("").items.first?.text == "wave")
        #expect(s.suggest("").items.first?.source == .line)
        #expect(CommandSuggester.normalizeLine("You see Cid wave at Dee.") == "you see * wave at *.")
        #expect(CommandSuggester.normalizeLine("Ann gives you 12 gold coins.") == "ann gives you # gold coins.")
        #expect(CommandSuggester.normalizeLine("<100 50>") == nil)
    }

    @Test func greekKeysEndInAFinalSigmaAsJavasLowerCaseDoes() {
        // Android's keys are Kotlin's lowercase(), which ends a word's capital sigma in ς: a profile's file moves
        // between the two
        #expect(CommandSuggester.normalizeCommand("ΟΔΟΣ ΒΟΡΡΑΣ") == "οδος βορρας")
        #expect(CommandSuggester.normalizeCommand("ΣΑΣ") == "σας")
        // CaseMapper looks at the characters either side alone; with İ in the text, ICU skips the case-ignorable "."
        #expect("ΑΣ.Β".lowercasedAsJava == "ας.β")
        #expect("Α.Σ".lowercasedAsJava == "α.σ")
        // By general category, as Android's Character.isLowerCase: U+0345 is a mark, though Unicode calls it lower case
        #expect("ΑΣ\u{0345}".lowercasedAsJava == "ας\u{0345}")
        #expect("İ Α.Σ".lowercasedAsJava == "i\u{0307} α.ς")
        #expect(CommandSuggester.normalizeLine("ΟΔΟΣ προς τον Βορρά.") == "οδος προς τον *.")
        let words = OutputWords(window: 10)
        words.add("ΟΔΟΣ")
        words.add("οδος")
        #expect(words.completions("οδ").count == 1)
    }

    @Test func onlyLinesSinceTheLastSendArePredictionContext() {
        let s = suggester()
        s.observeLine("You are in a hall.")
        s.observeLine("The door is closed.")
        send(s, "open door")
        send(s, "look")
        // the hall and the door came before the last send, so it predicts nothing now
        #expect(s.suggest("").items.allSatisfy { $0.source != .line })
    }

    @Test func predictionsLiftMatchingHistoryWhileTyping() {
        let s = suggester()
        for _ in 0..<5 { send(s, "order ale") }
        s.observeLine("The door is closed.")
        send(s, "open door")
        send(s, "look")
        s.observeLine("The door is closed.")
        #expect(texts(s, "o").first == "open door")
    }

    @Test func anEmptyInputFallsBackToFrecentHistory() {
        let s = suggester()
        send(s, "score", "score", "inventory")
        let items = s.suggest("").items
        #expect(Set(items.map(\.text)) == ["score", "inventory"])
        #expect(items.allSatisfy { $0.kind == .command })
    }

    @Test func outputWordsCompleteTheWordAtTheCursor() {
        let s = suggester()
        s.observeLine("A grizzled goblin stands here, guarding a golden key.")
        s.observeLine("The goblin snarls at you.")
        let words = s.suggest("kill go").items.filter { $0.kind == .word }
        // the newest first
        #expect(words.map(\.text) == ["kill goblin", "kill golden"])
        #expect(words.map(\.label) == ["goblin", "golden"])
        #expect(words.allSatisfy { $0.source == .output })
        #expect(s.suggest("kill go").ghost == "blin", "ghost text for the top word")
    }

    @Test func aWordInTheMiddleIsReplacedWholeAndTheCursorFollowsIt() throws {
        let s = suggester()
        s.observeLine("You see a goblin.")
        // the cursor after "go": the whole "gob" is replaced
        let words = s.suggest("kill gob now", cursor: 7).items.filter { $0.kind == .word }
        #expect(words.count == 1)
        let word = try #require(words.first)
        #expect(word.text == "kill goblin now")
        #expect(word.cursor == 11)
        // no ghost text: the cursor is not at the end
        #expect(s.suggest("kill gob now", cursor: 7).ghost == nil)
        // a space before the cursor: no word to complete
        #expect(s.suggest("kill ").items.allSatisfy { $0.kind != .word })
    }

    @Test func outputWordsAreBoundedByTheWindow() {
        let s = suggester(CommandSuggester.Config(outputWordWindow: 3))
        s.observeLine("dragon")
        s.observeLine("one two three")
        #expect(s.suggest("dr").items.isEmpty)
        s.observeLine("dragon")
        #expect(texts(s, "dr") == ["dragon"])
    }

    @Test func theSameTextFromTwoSourcesIsListedOnceWithTheBetterScore() {
        let s = suggester()
        send(s, "kill goblin")
        s.observeLine("A goblin is here.")
        let items = s.suggest("kill gob").items.filter { $0.text == "kill goblin" }
        #expect(items.count == 1)
        // the history prefix match outscores the word
        #expect(items.first?.source == .history)
    }

    @Test func theLimitHolds() {
        let s = suggester()
        for n in 0..<30 { send(s, "say \(n)") }
        #expect(s.suggest("say", limit: 5).items.count == 5)
    }

    @Test func theHistoryCapEvictsTheLeastFrecent() {
        let s = suggester(CommandSuggester.Config(maxHistory: 3))
        send(s, "north", "north", "south", "south", "east")
        clock.now += 10 * day
        send(s, "west", "up")
        #expect(s.historySize == 3)
        let left = Set(texts(s, ""))
        #expect(left.subtracting(["north"]) == ["west", "up", "south"])
        #expect(!left.contains("east"))
    }

    @Test func overlongCommandsAreNotRecorded() {
        let s = suggester(CommandSuggester.Config(maxCommandLength: 10))
        send(s, "say this is far too long")
        #expect(s.historySize == 0)
    }

    @Test func theSequenceTablesAreBounded() {
        let s = suggester(CommandSuggester.Config(maxNextPerKey: 2))
        send(s, "look", "a1", "look", "a2", "look", "a3", "look")
        let predicted = s.suggest("").items.filter { $0.source == .sequence }.map(\.text)
        #expect(Array(predicted.sorted().reversed()) == ["a3", "a2"])
    }

    @Test func hiddenInputNeverEntersAnyStoreOrPrediction() {
        let s = suggester()
        let secret = "hunter2 secret"
        s.observeLine("What is your password?")
        send(s, "connect bob")
        s.observeLine("What is your password?")
        s.recordSent(secret, hidden: true)
        s.observeLine("Welcome back!")
        send(s, "look")
        s.recordSent(secret, hidden: true)
        send(s, "score")
        s.observeLine("What is your password?")

        for input in ["", "h", "hu", "hunter", "hs", "secret", "s"] {
            let texts = s.suggest(input).items.map(\.text)
            #expect(texts.allSatisfy { !$0.contains("hunter") && !$0.contains("secret") }, "'\(input)' suggested the secret: \(texts)")
        }
        let saved = s.save()
        #expect(!saved.contains("hunter") && !saved.contains("secret"))
        #expect(s.historySize == 3)
    }

    @Test func hiddenInputBreaksTheSequence() {
        let s = suggester()
        send(s, "connect bob")
        s.recordSent("hunter2", hidden: true)
        send(s, "look")
        send(s, "connect bob")
        // "look" never followed "connect bob" directly
        #expect(s.suggest("").items.allSatisfy { !($0.text == "look" && $0.source == .sequence) })
    }

    @Test func forgetRemovesACommandEverywhere() {
        let s = suggester()
        send(s, "kill rat", "loot", "kill rat")
        s.forget("LOOT")
        #expect(!texts(s, "").contains("loot"))
        #expect(texts(s, "lo").isEmpty)
    }

    @Test func searchFindsHistoryLooselyBestMatchFirst() {
        let s = suggester()
        send(s, "get coins from corpse", "look", "say hello", "go")
        #expect(s.search("gc", limit: 10) == ["get coins from corpse"])
        // A prefix outranks a scattered match, and a query that is no subsequence finds nothing
        #expect(s.search("go", limit: 10) == ["go", "get coins from corpse"])
        #expect(s.search("xyz", limit: 10) == [])
        #expect(s.search("  SAY ", limit: 10) == ["say hello"])
    }

    @Test func searchRanksEqualMatchesByFrecency() {
        let s = suggester()
        send(s, "open gate")
        for _ in 0..<5 { send(s, "open door") }
        #expect(s.search("open", limit: 10) == ["open door", "open gate"])
        // Used often but long ago counts less than once just now
        clock.now += 60 * day
        send(s, "open gate")
        #expect(s.search("open", limit: 10) == ["open gate", "open door"])
    }

    @Test func aBlankSearchListsTheWholeHistoryMostFrecentFirstUpToTheLimit() {
        let s = suggester()
        send(s, "look", "north")
        for _ in 0..<3 { send(s, "score") }
        #expect(s.search("", limit: 10) == ["score", "north", "look"])
        #expect(s.search(" ", limit: 2) == ["score", "north"])
        #expect(s.search("", limit: 0) == [])
    }

    @Test func searchOffersOnlyWhatWasSent() {
        let s = suggester()
        send(s, "kill rat", "loot", "kill rat")
        s.observeLine("You see a lantern.")
        #expect(s.search("lan", limit: 10) == [])
        // No prediction lifts "loot", the usual next command, over the more frecent "kill rat"
        #expect(s.search("", limit: 10) == ["kill rat", "loot"])
        s.recordSent("hunter2", hidden: true)
        #expect(s.search("hunter", limit: 10) == [])
        s.forget("Loot")
        #expect(s.search("", limit: 10) == ["kill rat"])
    }

    // Exit tests came with Swift 6.2, and run only where a test can start a process: not on iOS
    #if compiler(>=6.2) && (os(macOS) || os(Linux))
    @Test func aNegativeSearchLimitIsRefused() async {
        await #expect(processExitsWith: .failure) {
            _ = CommandSuggester().search("a", limit: -1)
        }
    }

    @Test func aCursorOutsideTheInputIsRefused() async {
        await #expect(processExitsWith: .failure) {
            _ = CommandSuggester().suggest("abc", cursor: 4)
        }
    }
    #endif

    @Test func clearForgetsEverything() {
        let s = suggester()
        send(s, "kill rat", "loot")
        s.observeLine("A goblin is here.")
        s.clear()
        #expect(s.suggest("").items.isEmpty)
        #expect(s.suggest("gob").items.isEmpty)
    }

    @Test func concurrentCallsAreSafe() {
        let s = suggester()
        DispatchQueue.concurrentPerform(iterations: 4) { t in
            // suggest is the slow one
            for i in 0..<(t == 2 ? 200 : 2000) {
                switch t {
                case 0: s.recordSent("command \(i)")
                case 1: s.observeLine("A goblin \(i) stands here.")
                case 2: _ = s.suggest("co")
                default: _ = s.save()
                }
            }
        }
        #expect(s.historySize == 2000)
    }

    @Test func thousandsOfEntriesStayFast() {
        let s = suggester()
        let verbs = ["kill", "get", "put", "open", "close", "look at", "cast", "say"]
        for verb in verbs {
            for n in 1...500 { s.recordSent("\(verb) thing\(n)") }
        }
        #expect(s.historySize == 4000)
        for _ in 0..<5 { _ = s.suggest("gt") }
        // The thread's own CPU time, not the clock's: the tests run side by side on a simulator CI shares with other
        // jobs, and a clock also counts the time the thread waits for a core, which on a busy runner is many times
        // what suggest takes. The fastest of 20 calls, as caches and the core's speed still vary
        var fastest = Double.infinity
        for _ in 0..<20 {
            let start = threadSeconds()
            _ = s.suggest("gt1")
            fastest = min(fastest, (threadSeconds() - start) * 1000)
        }
        // Android's bound; a debug build is several times slower than the release the app ships
        #expect(fastest < 50, "\(fastest) ms a call")
    }
}
