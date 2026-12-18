import Testing
@testable import MudletSuggest

/// A CommandSuggester that remembers every text it was given
private final class RecordingSuggester: Suggester, @unchecked Sendable {
    let real = CommandSuggester()
    var asked: [String] = []
    var recorded: [(String, Bool)] = []
    var observed: [String] = []

    func suggest(_ input: String, cursor: Int, limit: Int) -> Suggestions {
        asked.append(input)
        return real.suggest(input, cursor: cursor, limit: limit)
    }

    func recordSent(_ text: String, hidden: Bool) {
        recorded.append((text, hidden))
        real.recordSent(text, hidden: hidden)
    }

    func observeLine(_ line: String) {
        observed.append(line)
        real.observeLine(line)
    }

    func search(_ query: String, limit: Int) -> [String] { real.search(query, limit: limit) }
    func forget(_ command: String) { real.forget(command) }
    func save() -> String { real.save() }
    func load(_ text: String) -> CommandSuggester.LoadResult { real.load(text) }

    var everything: [String] { asked + recorded.map(\.0) + observed }
}

final class SuggestionSessionTests {
    let worker = FakeWorker()
    private let suggester = RecordingSuggester()
    let store = MemoryStore()
    let logged = Recorder<String>()
    let answers = Recorder<SuggestionSession.Answer>()

    private func session() -> SuggestionSession {
        let logged = logged
        let answers = answers
        let session = SuggestionSession(suggester: suggester, store: store, worker: worker, log: { message, _ in logged.add(message) })
        session.listener = { answers.add($0) }
        session.open()
        return session
    }

    private func searching(_ session: SuggestionSession) -> Recorder<SuggestionSession.SearchAnswer> {
        let searched = Recorder<SuggestionSession.SearchAnswer>()
        session.searchListener = { searched.add($0) }
        return searched
    }

    private func savedWith(_ commands: String...) -> String {
        let s = CommandSuggester()
        commands.forEach { s.recordSent($0) }
        return s.save()
    }

    private var onlyAnswer: SuggestionSession.Answer? {
        answers.all.count == 1 ? answers.all[0] : nil
    }

    @Test func typingIsAnsweredOnceItPauses() throws {
        let session = session()
        session.sent("look")
        worker.advance()
        for typed in ["l", "lo", "loo"] {
            session.inputChanged(typed, cursor: typed.count)
            worker.advance(SuggestionSession.typingDelayMillis - 1)
        }
        #expect(suggester.asked == [], "nothing asked while typing goes on")
        worker.advance(1)
        #expect(suggester.asked == ["loo"])
        let answer = try #require(onlyAnswer)
        #expect(answer.input == "loo" && answer.cursor == 3)
        #expect(answer.suggestions.items.map(\.text) == ["look"])
        #expect(answer.suggestions.ghost == "k")
    }

    @Test func anAnswerHasAtMostTheLimit() {
        let session = session()
        for n in 1...9 { session.sent("say \(n)") }
        session.inputChanged("say", cursor: 3)
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(onlyAnswer?.suggestions.items.count == SuggestionSession.limit)
    }

    @Test func anEmptyLineAfterASendShowsTheNextCommand() {
        let session = session()
        for command in ["kill rat", "loot", "kill rat"] {
            session.sent(command)
            session.inputChanged("", cursor: 0)
        }
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(onlyAnswer?.suggestions.items.first?.text == "loot")
    }

    @Test func aSendWhileTheSavedStateLoadsIsLearnedOnTopOfIt() {
        store.text = savedWith("open door")
        let session = session()
        session.sent("north")
        session.inputChanged("", cursor: 0)
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(Set(onlyAnswer?.suggestions.items.map(\.text) ?? []) == ["open door", "north"])
    }

    @Test func hiddenInputIsNeverAnsweredOrKept() {
        let session = session()
        session.sent("north")
        session.inputChanged("hunt", cursor: 4)
        session.hiddenChanged(true)
        session.inputChanged("hunter2", cursor: 7)
        session.sentHidden()
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect(answers.all.isEmpty, "nothing answered while input is hidden")
        session.hiddenChanged(false)
        session.inputChanged("", cursor: 0)
        session.save()
        worker.advance(SuggestionSession.typingDelayMillis)

        #expect(suggester.recorded.map(\.0) == ["north", ""])
        #expect(suggester.recorded.map(\.1) == [false, true])
        #expect(suggester.everything.allSatisfy { !$0.contains("hunt") })
        #expect(!(store.text ?? "").contains("hunt"))
        // The hidden send ends the sequence: "north" no longer predicts anything, so the empty line offers history
        #expect(onlyAnswer?.suggestions.items.map(\.source) == [.history])
    }

    @Test func whatWasLearnedIsSavedAWhileAfterASend() {
        let session = session()
        session.sent("look")
        worker.advance(SuggestionSession.saveDelayMillis - 1)
        session.sent("north")
        #expect(store.saves == 0)
        worker.advance(1)
        #expect(store.saves == 1, "one save for both sends")
        #expect((store.text ?? "").contains("look") && (store.text ?? "").contains("north"))
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect(store.saves == 1)

        session.save()
        worker.advance()
        #expect(store.saves == 1, "nothing new to save")
        session.sent("east")
        session.save()
        worker.advance()
        #expect(store.saves == 2)
        #expect((store.text ?? "").contains("east"))
    }

    @Test func aFailedSaveIsLoggedWithoutTheCommandAndTriedAgain() {
        let session = session()
        store.failSave = true
        session.sent("tell bob my secret")
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect(logged.all.count == 1)
        #expect(logged.all.allSatisfy { !$0.contains("secret") })

        store.failSave = false
        session.sent("look")
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect((store.text ?? "").contains("tell bob my secret"))
    }

    @Test func afterAFailedLoadNothingIsSavedButSuggestionsGoOn() {
        store.text = "kept"
        store.failLoad = true
        let session = session()
        session.sent("look")
        session.inputChanged("l", cursor: 1)
        session.save()
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect(logged.all.count == 1)
        #expect(store.text == "kept")
        #expect(onlyAnswer?.suggestions.items.map(\.text) == ["look"])
    }

    @Test func aDamagedSaveIsLoggedAndTheRestKept() {
        store.text = savedWith("look") + "nonsense\n"
        let session = session()
        session.inputChanged("l", cursor: 1)
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(logged.all.count == 1)
        #expect(onlyAnswer?.suggestions.items.map(\.text) == ["look"])
    }

    @Test func theEchoOfASendIsNotLearnedFrom() {
        let session = session()
        session.sent("look")
        session.linesShown(["HP:100> look", "You see a door."])
        session.sent("north")
        session.linesShown(["A dark room."])
        session.linesShown(["north"])
        worker.advance()
        #expect(suggester.observed == ["You see a door.", "A dark room."])

        // An echo that does not come within three lines is not looked for any more
        session.sent("east")
        session.linesShown(["line 1", "line 2", "line 3", "> east"])
        worker.advance()
        #expect(Array(suggester.observed.dropFirst(2)) == ["line 1", "line 2", "line 3", "> east"])

        // Only the whole command at the end of a line is its echo
        session.sent("n")
        session.linesShown(["An open plain", "HP:9>n"])
        worker.advance()
        #expect(Array(suggester.observed.dropFirst(6)) == ["An open plain"])
    }

    @Test func linesShownTogetherAreLearnedFromInOneTask() {
        let session = session()
        session.sent("look")
        worker.advance()
        let before = worker.pending
        session.linesShown(["HP:100> look", "You see a door.", "A dark room."])
        #expect(worker.pending == before + 1, "one task for the lines of one call")
        worker.advance()
        #expect(suggester.observed == ["You see a door.", "A dark room."])

        session.linesShown([])
        #expect(worker.pending == before, "no task for no lines")
    }

    @Test func aSearchIsAnsweredOnTheWorkerAndANewerOneDropsAnOlder() {
        let session = session()
        let searched = searching(session)
        for command in ["open door", "look", "open gate", "open door"] { session.sent(command) }
        session.search("o")
        session.search("op")
        #expect(searched.all.isEmpty, "answered on the worker, not in the call")
        worker.advance()
        #expect(searched.all == [SuggestionSession.SearchAnswer(query: "op", commands: ["open door", "open gate"])])
    }

    @Test func aSearchHasAtMostTheSearchLimit() {
        let session = session()
        let searched = searching(session)
        for n in 1...(SuggestionSession.searchLimit + 5) { session.sent("say \(n)") }
        session.search("")
        worker.advance()
        #expect(searched.all.first?.commands.count == SuggestionSession.searchLimit)
    }

    @Test func nothingIsSearchedWhileInputIsHidden() {
        let session = session()
        let searched = searching(session)
        session.sent("north")
        session.search("n")
        session.hiddenChanged(true)
        session.search("")
        worker.advance()
        #expect(searched.all.isEmpty, "a search asked for before input was hidden is dropped too")
        session.hiddenChanged(false)
        session.search("")
        worker.advance()
        #expect(searched.all.map(\.commands) == [["north"]])
    }

    @Test func aForgottenCommandIsGoneAndTheForgettingSaved() {
        let session = session()
        let searched = searching(session)
        session.sent("look")
        session.sent("loot")
        worker.advance(SuggestionSession.saveDelayMillis)
        let saves = store.saves
        session.forget("loot")
        session.search("lo")
        worker.advance()
        #expect(searched.all.map(\.commands) == [["look"]])
        #expect(store.saves == saves, "not saved at once")
        worker.advance(SuggestionSession.saveDelayMillis)
        #expect(store.saves == saves + 1)
        #expect(!(store.text ?? "").contains("loot"))
        #expect((store.text ?? "").contains("look"))
    }

    @Test func aDiscardedSessionSavesNothingMore() {
        let session = session()
        worker.advance()
        session.sent("look")
        session.discard()
        worker.advance(SuggestionSession.saveDelayMillis)
        session.save()
        worker.advance()
        #expect(store.saves == 0, "the save the send asked for is not written after the discard")
        #expect(store.text == nil)
    }

    @Test func openLoadsOnce() {
        store.text = savedWith("look")
        let session = session()
        worker.advance()
        session.sent("north")
        session.open()
        session.inputChanged("", cursor: 0)
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(Set(onlyAnswer?.suggestions.items.map(\.text) ?? []) == ["look", "north"])
    }

    @Test func withoutAListenerAnswersAreDropped() {
        let session = session()
        session.listener = nil
        session.inputChanged("x", cursor: 1)
        worker.advance(SuggestionSession.typingDelayMillis)
        #expect(worker.pending == 0)
        #expect(answers.all.isEmpty)
        #expect(store.text == nil)
    }
}
