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

    // Not async, and answered before chosen returns: a pick asked during a main-thread call into the engine is answered
    // from the picker's callback, as a main-actor job queued for later may never run in the engine's nested run loop
    @Test func theFileChosenIsCopiedIntoTheGamesFolderAndAnsweredBeforeChosenReturns() throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        try "old".write(to: game.appendingPathComponent("map.dat"), atomically: true, encoding: .utf8)
        requests.ask(id: 5, folder: false, title: "", location: game.path)
        requests.choose()
        requests.chosen(try picked("the map", named: "map.dat"))

        let copy = game.appendingPathComponent("map (2).dat")
        #expect(answers.given.map(\.0) == [5])
        #expect(answers.given.map(\.1) == [copy.path])
        #expect(try String(contentsOf: copy, encoding: .utf8) == "the map")
        #expect(try String(contentsOf: game.appendingPathComponent("map.dat"), encoding: .utf8) == "old")
        #expect(requests.pending == nil)
    }

    @Test func aFolderOutsideTheAppsFilesGetsNoCopy() throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 6, folder: false, title: "", location: outside.path)
        requests.choose()
        requests.chosen(try picked("x", named: "x.txt"))
        #expect(answers.given.map(\.1) == [""])
        #expect(requests.notCopied)
    }

    @Test func aPickAskedWhileTheFileCouldNotBeCopiedIsPromptedOnceThatAlertGoes() throws {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 13, folder: false, title: "", location: outside.path)
        requests.choose()
        requests.chosen(try picked("x", named: "x.txt"))
        requests.ask(id: 14, folder: false, title: "again", location: game.path)
        #expect(!requests.prompting, "one alert at a time: the prompt would be lost under the one showing")
        requests.notCopied = false
        #expect(requests.prompting)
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

    @Test func aNewerPickReplacesThePendingOneAndALateAnswerIsDropped() throws {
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
        requests.chosen(try picked("late", named: "late.txt"))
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

    @Test func aPickTheEngineEndedClosesAndAnotherIdLeavesItBe() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.ask(id: 12, folder: false, title: "", location: game.path)
        requests.drop(id: 11)
        #expect(requests.pending?.id == 12)
        requests.choose()
        requests.drop(id: 12)
        #expect(requests.pending == nil)
        #expect(!requests.importing)
        requests.pickerCancelled()
        #expect(answers.given.isEmpty)
    }

    // Of an iPad's windows, the prompt shows in the one last made active as it began, and stays there
    @Test func thePromptShowsInTheSceneLastMadeActiveAsItBegan() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.ask(id: 1, folder: false, title: "", location: game.path)
        #expect(requests.shownIn == nil, "no scene yet")
        requests.sceneActive(first)
        #expect(requests.shownIn == first, "the first scene to come")
        requests.cancel()
        #expect(requests.shownIn == nil, "nothing to show")

        requests.sceneActive(second)
        requests.ask(id: 2, folder: false, title: "", location: game.path)
        #expect(requests.shownIn == second)
        requests.sceneActive(first)
        #expect(requests.shownIn == second, "it stays where it began")
        requests.ask(id: 3, folder: false, title: "", location: game.path)
        #expect(requests.shownIn == second, "a newer pick replaces it there")
        requests.cancel()

        requests.ask(id: 4, folder: false, title: "", location: game.path)
        #expect(requests.shownIn == first)
        requests.sceneGone(first)
        #expect(requests.shownIn == second, "its scene went")
        #expect(requests.prompting)
        #expect(answers.given.map(\.0) == [1, 2, 3])
    }

    // The system's picker goes with its scene, telling nothing
    @Test func aPickersSceneGoingIsACancel() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let scene = UUID()
        requests.sceneActive(scene)
        requests.sceneActive(UUID())
        requests.sceneActive(scene)
        requests.ask(id: 5, folder: false, title: "", location: game.path)
        requests.choose()
        requests.sceneGone(scene)
        #expect(answers.given.map(\.0) == [5])
        #expect(answers.given.map(\.1) == [""])
        #expect(!requests.presenting)
        #expect(!requests.importing, "no other scene presents a picker for a pick no longer there")
    }

    // An iPad's window the player left for another: its prompt follows them, its picker is a cancel
    @Test func aPromptMovesFromASceneThatGoesToTheBackgroundToOneInFront() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.ask(id: 7, folder: false, title: "", location: game.path)
        requests.sceneInBackground(second)
        requests.settle()
        #expect(requests.shownIn == first, "another scene's leaving moves nothing")
        requests.sceneInBackground(first)
        requests.settle()
        #expect(requests.shownIn == first, "none is in front to move to")
        requests.sceneActive(second)
        requests.settle()
        #expect(requests.shownIn == second, "the one that came to the front")
        #expect(requests.prompting)
        #expect(answers.given.isEmpty)

        requests.sceneActive(first)
        requests.choose()
        requests.sceneInBackground(second)
        #expect(answers.given.isEmpty, "not until the scenes settle")
        requests.settle()
        #expect(answers.given.map(\.0) == [7])
        #expect(answers.given.map(\.1) == [""])
        #expect(!requests.importing)
    }

    // The whole app going to the background, the Home screen, say, moves nothing and cancels no picker
    @Test func aPickerStaysAsTheWholeAppGoesToTheBackground() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.ask(id: 9, folder: false, title: "", location: game.path)
        requests.choose()
        requests.sceneInBackground(first)
        requests.sceneInBackground(second)
        requests.settle()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.settle()
        #expect(requests.shownIn == first)
        #expect(requests.importing)
        #expect(answers.given.isEmpty)
    }

    // What follows a pick runs in the main run loop's nested runs, where a call into the engine waits for its answer,
    // and where this test's own main-actor job keeps any other from running
    @Test func overlayWorkRunsInANestedRunOfTheMainRunLoop() {
        final class Ran { var yes = false }
        let ran = Ran()
        OverlayWindow.later(0) { ran.yes = true }
        let until = Date(timeIntervalSinceNow: 2)
        while !ran.yes && Date() < until {
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
        #expect(ran.yes)
    }

    // Moved once its scene went, a pick stays in the scene it moved to as others come to the front
    @Test func aPickMovedFromASceneThatWentStaysWhereItMoved() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.ask(id: 10, folder: false, title: "", location: game.path)
        requests.sceneGone(first)
        #expect(requests.shownIn == second)
        requests.choose()
        requests.sceneActive(UUID())
        requests.settle()
        #expect(requests.shownIn == second)
        #expect(requests.importing)
        #expect(answers.given.isEmpty)
    }

    // Another window closing leaves the pick, and its picker, as they are
    @Test func anotherScenesGoingLeavesThePickAlone() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.ask(id: 13, folder: false, title: "", location: game.path)
        requests.choose()
        requests.sceneGone(second)
        requests.settle()
        #expect(requests.shownIn == first)
        #expect(requests.importing)
        #expect(answers.given.isEmpty)
    }

    // Two windows side by side, the one last made active put away: a pick begins in the one left in front
    @Test func aPickBeginsInASceneInFront() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.sceneInBackground(first)
        requests.ask(id: 11, folder: false, title: "", location: game.path)
        #expect(requests.shownIn == second)
    }

    // The alert that a file could not be copied moves as a prompt does
    @Test func theAlertThatAFileCouldNotBeCopiedMovesToASceneInFront() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        let first = UUID()
        let second = UUID()
        requests.sceneActive(second)
        requests.sceneActive(first)
        requests.ask(id: 12, folder: false, title: "", location: game.path)
        requests.choose()
        requests.pickerFailed()
        #expect(requests.notCopied)
        #expect(requests.shownIn == first)
        requests.sceneInBackground(first)
        requests.settle()
        #expect(requests.shownIn == second)
        #expect(answers.given.map(\.0) == [12])
    }

    @Test func aPromptThatCouldNotBeShownGivesTheScriptNoFile() {
        defer { cleanUp() }
        let answers = Answers()
        let requests = requests(answers)
        requests.sceneActive(UUID())
        requests.notCopied = true
        requests.ask(id: 6, folder: false, title: "", location: game.path)
        requests.dropUnshown()
        #expect(answers.given.map(\.0) == [6])
        #expect(answers.given.map(\.1) == [""])
        #expect(!requests.presenting)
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
    private let screen = UUID()

    @Test func aPageOpensOnlyFromAGameScreenInFront() {
        let system = System()
        let opener = opener(system)
        #expect(!opener.open(page), "no screen yet")
        opener.screenAppeared(screen, active: true)
        #expect(opener.open(page))
        #expect(system.opened == [page])

        opener.phase(.background, was: .active, screen: screen)
        opener.phase(.active, was: .background, screen: screen)
        opener.screenDisappeared(screen)
        #expect(!opener.open(page), "the screen went")
        #expect(system.opened.count == 1)
    }

    // An iPad's other window going to the background leaves the game in front able to open its pages
    @Test func aPageOpensWhileAnyGameScreensSceneIsActive() {
        let system = System()
        let opener = opener(system)
        let other = UUID()
        opener.screenAppeared(screen, active: true)
        opener.screenAppeared(other, active: true)
        opener.phase(.background, was: .active, screen: other)
        #expect(opener.open(page))
        opener.screenDisappeared(screen)
        opener.phase(.active, was: .background, screen: other)
        #expect(opener.open(page), "the other's return to the front")
        opener.screenDisappeared(other)
        #expect(!opener.open(page), "no screen shows")
        #expect(system.opened.count == 2)
    }

    // A full-screen cover over the game screen, as the script library, makes it disappear and appear again, which
    // its scene's phase does not change for
    @Test func aScreenAppearingAgainInAnActiveSceneOpensPages() {
        let system = System()
        let opener = opener(system)
        opener.screenAppeared(screen, active: true)
        opener.screenDisappeared(screen)
        opener.phase(.background, was: .active, screen: screen)
        opener.phase(.active, was: .background, screen: screen)
        #expect(!opener.open(page), "covered")
        opener.screenAppeared(screen, active: true)
        #expect(opener.open(page))
    }

    @Test func aPageIsRefusedWhileTheAppIsNotActive() {
        let system = System()
        let opener = opener(system)
        opener.screenAppeared(screen, active: true)
        opener.phase(.inactive, was: .active, screen: screen)
        #expect(!opener.open(page))
        #expect(system.opened.isEmpty)
    }

    @Test func comingBackToTheFrontLetsTheNextPageOpen() {
        let system = System()
        let opener = opener(system)
        opener.screenAppeared(screen, active: true)
        #expect(opener.open(page))
        #expect(!opener.open(page))
        // A screen showing again, as a cover over it closes, is no return to the front
        opener.screenDisappeared(screen)
        opener.screenAppeared(screen, active: true)
        #expect(!opener.open(page))

        opener.phase(.background, was: .active, screen: screen)
        opener.phase(.active, was: .background, screen: screen)
        #expect(opener.open(page))
        #expect(system.opened.count == 2)
    }

    @Test func aPageTheSystemCouldNotOpenGivesTheTurnBack() async {
        let system = System()
        system.opens = false
        let opener = opener(system)
        opener.screenAppeared(screen, active: true)
        #expect(opener.open(page))
        for _ in 0..<10 { await Task.yield() }
        system.opens = true
        #expect(opener.open(page))
        #expect(system.opened.count == 2)
    }

    // The turn is given back outside open(), whose access to the page rules is still going on: a trap otherwise
    @Test func aSystemThatAnswersAtOnceGivesTheTurnBackLater() async {
        var opened = 0
        let opener = ScriptWebPageOpener { _, done in
            opened += 1
            done(false)
        }
        opener.screenAppeared(screen, active: true)
        #expect(opener.open(page))
        for _ in 0..<10 { await Task.yield() }
        #expect(opener.open(page))
        #expect(opened == 2)
    }
}

/// A script's clipboard, on the main actor as IEngineHost is
@MainActor
struct ScriptClipboardTests {
    @Test func whatAScriptWritesItReads() {
        ScriptClipboard.setText("north;open door")
        #expect(ScriptClipboard.text() == "north;open door")
    }
}
