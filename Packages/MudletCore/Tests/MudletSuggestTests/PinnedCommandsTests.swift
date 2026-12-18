import Foundation
import Testing
@testable import MudletSuggest

final class PinnedCommandsTests {
    let worker = FakeWorker()
    let store = MemoryStore()
    let logged = Recorder<String>()
    let shown = Recorder<[String]>()
    let dir: URL

    init() throws {
        dir = try temporaryDirectory("pins")
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    // Opened before the listener is set, as the app does
    private func pins(_ s: (any SuggestStore)? = nil, max: Int = PinnedCommands.maxPins) -> PinnedCommands {
        let logged = logged
        let shown = shown
        let pins = PinnedCommands(store: s ?? store, worker: worker, log: { message, _ in logged.add(message) }, max: max)
        pins.open()
        pins.listener = { shown.add($0) }
        return pins
    }

    private func saved(_ lines: String...) -> String {
        ([PinnedCommands.header] + lines).map { $0 + "\n" }.joined()
    }

    @Test func pinsAreListedInTheOrderPinnedAndSavedAtOnce() {
        let pins = pins()
        worker.advance()
        #expect(shown.all == [[]], "the load is listed, empty")
        pins.pin("open door")
        pins.pin(" kill rat ")
        #expect(shown.all.count == 1, "changed on the worker, not in the call")
        worker.advance()
        #expect(shown.all == [[], ["open door"], ["open door", "kill rat"]])
        #expect(store.saves == 2)
        #expect(store.text == saved("open door", "kill rat"))
    }

    @Test func whatIsSavedLoadsBackFromTheProfilesFile() throws {
        let file = SuggestFile.pinsForProfile(dir, "Achaea")
        let first = pins(file)
        for command in ["open door", "say a\tb\\c", "line\nbreak"] { first.pin(command) }
        worker.advance()
        shown.all.removeAll()
        _ = pins(file)
        worker.advance()
        #expect(shown.all == [["open door", "say a\tb\\c", "line\nbreak"]])
        #expect(try String(contentsOf: file.file, encoding: .utf8).split(separator: "\n").count == 4, "one line per command")
        #expect(fileNames(dir) == ["Achaea.pins"])
        #expect(logged.all.isEmpty)
    }

    @Test func eachProfileHasItsOwnPinsBesideItsSuggestions() throws {
        let achaea = pins(SuggestFile.pinsForProfile(dir, "Achaea"))
        achaea.pin("open door")
        worker.advance()
        try SuggestFile.forProfile(dir, "Achaea").save("suggestions")
        shown.all.removeAll()
        _ = pins(SuggestFile.pinsForProfile(dir, "Aardwolf"))
        worker.advance()
        #expect(shown.all == [[]])
        // A profile named like another's pins file has files of its own
        #expect(SuggestFile.forProfile(dir, "a.pins").file.lastPathComponent == "a.pins.txt")
        #expect(SuggestFile.pinsForProfile(dir, "a").file.lastPathComponent == "a.pins")
        #expect(fileNames(dir) == ["Achaea.pins", "Achaea.txt"])
        #expect(try SuggestFile.forProfile(dir, "Achaea").load() == "suggestions")
    }

    @Test func aCommandIsPinnedOnceAndABlankOrOverlongOneNever() {
        let pins = pins()
        let longest = String(repeating: "x", count: PinnedCommands.maxLength)
        pins.pin("open door")
        pins.pin("Open  Door")
        pins.pin("   ")
        pins.pin(longest + "x")
        pins.pin(longest)
        worker.advance()
        #expect(shown.all.last == ["open door", longest])
        #expect(store.saves == 2, "only real changes are saved")
    }

    @Test func theCapHolds() {
        let pins = pins(max: 3)
        for n in 1...4 { pins.pin("say \(n)") }
        worker.advance()
        #expect(shown.all.last == ["say 1", "say 2", "say 3"])
        #expect(store.saves == 3)
        pins.unpin("say 2")
        pins.pin("say 4")
        worker.advance()
        #expect(shown.all.last == ["say 1", "say 3", "say 4"])
        #expect(PinnedCommands.maxPins == 12)
    }

    @Test func unpinRemovesTheCommandAndSaves() {
        store.text = saved("open door", "kill rat")
        let pins = pins()
        worker.advance()
        pins.unpin("OPEN DOOR")
        pins.unpin("not pinned")
        worker.advance()
        #expect(shown.all.last == ["kill rat"])
        #expect(store.saves == 1)
        #expect(store.text == saved("kill rat"))
    }

    @Test func aNewListenerGetsTheListAsItIs() {
        store.text = saved("look")
        let pins = pins()
        worker.advance()
        let later = Recorder<[String]>()
        pins.listener = { later.add($0) }
        #expect(later.all.isEmpty, "on the worker")
        worker.advance()
        #expect(later.all == [["look"]])
        #expect(shown.all.count == 1, "the old listener gets nothing more")
    }

    @Test func aPinAskedForWhileTheFileLoadsIsAddedToWhatItHeld() {
        store.text = saved("look")
        let pins = pins()
        pins.pin("north")
        worker.advance()
        #expect(shown.all.last == ["look", "north"])
    }

    @Test func aDamagedFileLosesOnlyItsDamagedLines() {
        let tooLong = String(repeating: "x", count: PinnedCommands.maxLength + 1)
        store.text = saved("look", "bad \\q escape", "  ", "LOOK", tooLong, "say 1", "say 2", "say 3")
        _ = pins(max: 3)
        worker.advance()
        #expect(shown.all == [["look", "say 1", "say 2"]])
        #expect(logged.all == ["the saved pinned commands were damaged: recognised true, 5 lines skipped"])
    }

    @Test func aFileOfAnotherFormatGivesNoPinsAndIsReplacedAtTheNextChange() {
        store.text = "mudlet-pins 999\nlook\n"
        let pins = pins()
        worker.advance()
        #expect(shown.all == [[]])
        #expect(logged.all == ["the saved pinned commands were damaged: recognised false, 0 lines skipped"])
        pins.pin("north")
        worker.advance()
        #expect(store.text == saved("north"))
    }

    @Test func afterAFailedLoadNothingIsSavedButThePinsWork() {
        store.failLoad = true
        let pins = pins()
        pins.pin("north")
        worker.advance()
        #expect(shown.all.last == ["north"])
        #expect(store.saves == 0)
        #expect(logged.all.count == 1)
    }

    @Test func aFailedSaveIsLoggedWithoutTheCommandAndTriedAgainAtTheNextChange() {
        let pins = pins()
        store.failSave = true
        pins.pin("secret plan")
        worker.advance()
        #expect(shown.all.last == ["secret plan"])
        #expect(logged.all.count == 1)
        #expect(!(logged.all.first ?? "").contains("secret"))
        store.failSave = false
        pins.pin("north")
        worker.advance()
        #expect(store.text == saved("secret plan", "north"))
    }
}
