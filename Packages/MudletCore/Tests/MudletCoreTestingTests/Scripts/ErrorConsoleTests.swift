import MudletCore
import MudletCoreTesting
import Testing

// The error console's entries and its count of errors not yet seen
@MainActor @Suite struct ErrorConsoleTests {
    @Test func itReadsWhatTheEngineHasAndAddsWhatComes() {
        let engine = FakeEngine()
        engine.addError("first")
        let console = ErrorConsole(engine: engine)
        #expect(console.entries.map(\.message) == ["first"])
        console.entryAdded(ErrorConsoleEntry(n: 2, message: "second"))
        console.entryAdded(ErrorConsoleEntry(n: 3, debug: true, message: "a debugc line"))
        #expect(console.entries.map(\.n) == [1, 2, 3])
        #expect(console.unseen == 2, "errors, not debug lines")
        console.markSeen()
        #expect(console.unseen == 0)
        console.entryAdded(ErrorConsoleEntry(n: 4, message: "third"))
        #expect(console.unseen == 1)
    }

    // The engine sends profileOpened and then loads the profile, whose errors are queued behind it: the console made on
    // profileOpened has them in its first read already when their errorConsoleEntry calls come.
    @Test func anEntryItsFirstReadHadIsNotAddedAgain() {
        let engine = FakeEngine()
        engine.addError("while loading")
        let console = ErrorConsole(engine: engine)
        console.entryAdded(ErrorConsoleEntry(n: 1, message: "while loading"))
        console.entryAdded(ErrorConsoleEntry(n: 2, message: "after"))
        #expect(console.entries.map(\.n) == [1, 2])
        #expect(console.unseen == 2)
    }

    @Test func attachingReadsTheEngineAfreshAndANewInstancesErrorsAreUnseen() {
        let engine = FakeEngine()
        for message in ["first", "second", "third"] { engine.addError(message) }
        let console = ErrorConsole(engine: engine)
        console.markSeen()
        engine.frontend = nil
        engine.addError("while detached")
        console.attached(sameInstance: true)
        #expect(console.entries.last?.message == "while detached")
        #expect(console.unseen == 1, "only what came while it was detached")
        engine.clearErrorConsole()
        engine.addError("after the restart")
        console.attached(sameInstance: false)
        #expect(console.entries.map(\.message) == ["after the restart"], "the old instance's entries are gone")
        #expect(console.unseen == 1)
    }

    @Test func clearAsksTheEngineAndTheEngineSaysSo() {
        let engine = FakeEngine()
        let frontend = RecordingFrontend()
        engine.frontend = frontend
        engine.addError("first")
        let console = ErrorConsole(engine: engine)
        console.clear()
        #expect(engine.errorConsole().isEmpty)
        console.cleared()
        #expect(console.entries.isEmpty)
        #expect(console.clears == 1, "for who holds a copy, where an error comes at once after it")
    }

    @Test func itKeepsNoMoreThanTheEngineWould() {
        let console = ErrorConsole(engine: FakeEngine())
        for n in 1...(EngineLimits.maxErrorConsoleEntries + 5) {
            console.entryAdded(ErrorConsoleEntry(n: Int64(n), message: "e"))
        }
        #expect(console.entries.count == EngineLimits.maxErrorConsoleEntries)
        #expect(console.entries.first?.n == 6)
        let long = String(repeating: "x", count: EngineLimits.maxErrorConsoleChars / 2 + 1)
        console.entryAdded(ErrorConsoleEntry(n: 9000, message: long))
        console.entryAdded(ErrorConsoleEntry(n: 9001, message: long))
        #expect(console.entries.map(\.n) == [9001], "within its characters too")
    }
}
