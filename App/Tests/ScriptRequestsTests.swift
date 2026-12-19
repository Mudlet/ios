import Foundation
import SwiftUI
import Testing

@testable import Mudlet

/// A game script's file dialog: the pick the player answers, replaced by a newer one, a folder refused
@MainActor
struct ScriptFileRequestsTests {
    private let root: URL
    private let game: URL
    private let outside: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("scriptrequests-\(UUID().uuidString)")
        root = base.appendingPathComponent("app")
        game = root.appendingPathComponent("mudlet/profiles/Game")
        outside = base.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    private func cleanUp() { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }

    private func requests(_ answers: Answers) -> ScriptFileRequests {
        let requests = ScriptFileRequests(root: root)
        requests.answer = { answers.given.append(($0, $1)) }
        return requests
    }

    private final class Answers {
        var given: [(Int64, String)] = []
    }

    private func picked(_ text: String, named name: String) throws -> URL {
        let file = outside.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        return file
    }

    @Test func aCancelGivesTheScriptNoFile() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 3, folder: false, title: "Load a map", location: game.path)
        #expect(requests.pending?.title == "Load a map")
        #expect(requests.prompting)

        requests.cancel()
        #expect(answers.given.map(\.0) == [3])
        #expect(answers.given.map(\.1) == [""])
        #expect(requests.pending == nil)
        #expect(!requests.prompting)
    }

    @Test func thePickersCancelGivesNone() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 4, folder: false, title: "", location: game.path)
        requests.choose()
        #expect(requests.importing)
        #expect(!requests.prompting)
        requests.pickerCancelled()
        #expect(answers.given.map(\.1) == [""])
        #expect(!requests.notCopied)
    }

    @Test func theFileChosenIsCopiedIntoTheGamesFolder() async throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        try "old".write(to: game.appendingPathComponent("map.dat"), atomically: true, encoding: .utf8)
        requests.ask(id: 5, folder: false, title: "", location: game.path)
        requests.choose()
        await requests.chosen(try picked("the map", named: "map.dat"))

        let copy = game.appendingPathComponent("map (2).dat")
        #expect(answers.given.map(\.0) == [5])
        #expect(answers.given.map(\.1) == [copy.path])
        #expect(try String(contentsOf: copy, encoding: .utf8) == "the map")
        #expect(try String(contentsOf: game.appendingPathComponent("map.dat"), encoding: .utf8) == "old")
        #expect(requests.pending == nil)
    }

    @Test func aFolderOutsideTheAppsFilesGetsNoCopy() async throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 6, folder: false, title: "", location: outside.path)
        requests.choose()
        await requests.chosen(try picked("x", named: "x.txt"))
        #expect(answers.given.map(\.1) == [""])
        #expect(requests.notCopied)
    }

    @Test func aFolderPickIsAnsweredAtOnceWithNone() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 7, folder: true, title: "Where to save", location: game.path)
        #expect(answers.given.map(\.0) == [7])
        #expect(answers.given.map(\.1) == [""])
        #expect(requests.pending == nil)
    }

    @Test func aNewerPickReplacesThePendingOneAndALateAnswerIsDropped() async throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 8, folder: false, title: "first", location: game.path)
        requests.choose()
        requests.ask(id: 9, folder: false, title: "second", location: game.path)
        #expect(requests.pending?.id == 9)
        #expect(requests.prompting)
        #expect(!requests.importing)

        #expect(answers.given.map(\.0) == [8])
        #expect(answers.given.map(\.1) == [""])

        // The first pick's picker answering late
        await requests.chosen(try picked("late", named: "late.txt"))
        requests.pickerCancelled()
        #expect(answers.given.count == 1)
        #expect(requests.pending?.id == 9)

        requests.cancel()
        #expect(answers.given.map(\.0) == [8, 9])
        requests.cancel()
        #expect(answers.given.count == 2)
    }

    @Test func theEngineStoppingDropsThePickUnanswered() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 12, folder: false, title: "", location: game.path)
        requests.choose()
        requests.drop()
        #expect(requests.pending == nil)
        #expect(!requests.importing)
        #expect(!requests.prompting)
        requests.pickerCancelled()
        requests.cancel()
        #expect(answers.given.isEmpty)
    }

    @Test func aPickReplacedWhileItsFileIsCopiedIsNotAnswered() async throws {
        defer { cleanUp() }
        let answers = Answers()
        let copying = Gate()
        let requests = ScriptFileRequests(root: root) { file, into, root in
            await copying.wait()
            return ScriptFileRequests.copy(file, into: into, root: root)
        }
        requests.answer = { answers.given.append(($0, $1)) }
        requests.ask(id: 10, folder: false, title: "", location: game.path)
        requests.choose()
        let file = try picked("first", named: "first.txt")
        let copy = Task { await requests.chosen(file) }
        await copying.reached()
        requests.ask(id: 11, folder: false, title: "", location: game.path)
        await copying.open()
        await copy.value
        #expect(answers.given.map(\.0) == [10], "only the replaced pick's none")
        #expect(answers.given.map(\.1) == [""])
        #expect(requests.pending?.id == 11)
        #expect(!requests.notCopied)
    }

    /// Holds whoever waits until opened, and tells whether one is waiting
    private actor Gate {
        private var waiting: CheckedContinuation<Void, Never>?
        private var arrived: CheckedContinuation<Void, Never>?

        func wait() async {
            arrived?.resume()
            arrived = nil
            await withCheckedContinuation { waiting = $0 }
        }

        func reached() async {
            if waiting != nil { return }
            await withCheckedContinuation { arrived = $0 }
        }

        func open() {
            waiting?.resume()
            waiting = nil
        }
    }

    @Test func thePromptShowsTheScriptsTitleAboveWhy() {
        let why = String(localized: .scriptFileText)
        #expect(ScriptFileRequests.message(title: "") == why)
        #expect(ScriptFileRequests.message(title: "  ") == why)
        #expect(ScriptFileRequests.message(title: "Load a map") == "Load a map\n\n\(why)")
    }
}

/// A game script's web pages: only while a game's screen shows and the app is in front, one each return
@MainActor
struct ScriptWebPageOpenerTests {
    private final class System {
        var opened: [URL] = []
        var opens = true
    }

    private func opener(_ system: System) -> ScriptWebPageOpener {
        ScriptWebPageOpener { url, done in
            system.opened.append(url)
            let opens = system.opens
            Task { @MainActor in done(opens) }
        }
    }

    private let page = URL(string: "https://example.org/a") ?? URL(filePath: "/")

    @Test func aPageOpensOnlyFromAGameScreenInFront() {
        let system = System()
        let opener = opener(system)
        #expect(!opener.open(page), "no screen yet")
        opener.screenAppeared()
        opener.phase(.active, was: nil)
        #expect(opener.open(page))
        #expect(system.opened == [page])

        opener.phase(.background, was: .active)
        opener.phase(.active, was: .background)
        opener.screenDisappeared()
        #expect(!opener.open(page), "the screen went")
        #expect(system.opened.count == 1)
    }

    @Test func aPageIsRefusedWhileTheAppIsNotActive() {
        let system = System()
        let opener = opener(system)
        opener.screenAppeared()
        opener.phase(.active, was: nil)
        opener.phase(.inactive, was: .active)
        #expect(!opener.open(page))
        #expect(system.opened.isEmpty)
    }

    @Test func comingBackToTheFrontLetsTheNextPageOpen() {
        let system = System()
        let opener = opener(system)
        opener.screenAppeared()
        opener.phase(.active, was: nil)
        #expect(opener.open(page))
        #expect(!opener.open(page))
        // A screen showing again is no return to the front
        opener.screenAppeared()
        opener.phase(.active, was: nil)
        #expect(!opener.open(page))

        opener.phase(.background, was: .active)
        opener.phase(.active, was: .background)
        #expect(opener.open(page))
        #expect(system.opened.count == 2)
    }

    @Test func aPageTheSystemCouldNotOpenGivesTheTurnBack() async {
        let system = System()
        system.opens = false
        let opener = opener(system)
        opener.screenAppeared()
        opener.phase(.active, was: nil)
        #expect(opener.open(page))
        for _ in 0..<10 { await Task.yield() }
        system.opens = true
        #expect(opener.open(page))
        #expect(system.opened.count == 2)
    }
}

/// A script's clipboard read waits for the main thread, at once when called there
@MainActor
struct ScriptClipboardTests {
    @Test func onTheMainThreadItRunsAtOnce() {
        #expect(ScriptClipboard.onMain(wait: .milliseconds(10)) { 7 } == 7)
    }

    @Test func fromAnotherThreadItWaitsForTheMainThread() async {
        let value = await Task.detached { ScriptClipboard.onMain(wait: .seconds(5)) { 8 } }.value
        #expect(value == 8)
    }
}
