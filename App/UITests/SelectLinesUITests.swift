import UIKit
import XCTest

/// Selecting whole lines of the game's text, and copying, sharing them or putting them on the command line, against
/// the fake engine
final class SelectLinesUITests: UITestCase {
    private static let fountain = "A fountain splashes here. A guard watches you."

    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        scrollTo(game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func input(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["Command"].exists ? app.textFields["Command"] : app.secureTextFields["Password"]
    }

    @MainActor
    private func send(_ app: XCUIApplication, _ line: String) {
        let field = input(app)
        field.tap()
        field.typeText(line + "\n")
    }

    /// Logs in and looks, so the game's text holds the room's three lines
    @MainActor
    private func openLookedRoom(_ arguments: [String] = []) -> XCUIApplication {
        let app = openGame(arguments)
        send(app, "Ann")
        send(app, "secret")
        XCTAssertTrue(app.textFields["Command"].waitForExistence(timeout: 10))
        send(app, "look")
        XCTAssertTrue(app.staticTexts["Exits: north, south"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func openSheet(_ app: XCUIApplication) {
        app.buttons["Game"].tap()
        app.buttons["Select text"].tap()
        XCTAssertTrue(app.navigationBars["Select lines"].waitForExistence(timeout: 10))
    }

    /// The mouse's button held from one line to another. From near the first's foot, where the drag is over the next
    /// line by the time it is one
    @MainActor
    private func drag(_ app: XCUIApplication, from: String, to: String) {
        let start = app.staticTexts[from].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        let end = app.staticTexts[to].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.2, thenDragTo: end)
    }

    @MainActor
    func testADragOfTheMouseSelectsLinesWhichCommandCCopiesFromTheInputLine() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = openLookedRoom()
        let three = app.staticTexts["3 lines selected"]
        drag(app, from: "The Square", to: "Exits: north, south")
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[Self.fountain].firstMatch.isSelected)
        screenshot(app, named: "mouse-selection")
        try audit(app)
        let before = UIPasteboard.general.changeCount
        app.pressKey("c", modifierFlags: .command)
        XCTAssertTrue(three.waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(UIPasteboard.general.changeCount, before, "the lines copied")
        XCTAssertTrue(UIPasteboard.general.hasStrings)
        // From the last up to the first, ended by a click
        drag(app, from: "Exits: north, south", to: "The Square")
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        app.staticTexts[Self.fountain].firstMatch.click()
        XCTAssertTrue(three.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testCommandCCopiesTheLinesWithoutTheInputLineAndEscapeEndsTheSelection() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = openGame()
        let welcome = "Welcome to Fake MUD!"
        let one = app.staticTexts["1 line selected"]
        let line = app.staticTexts[welcome].firstMatch
        let start = line.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let end = line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.click(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        let before = UIPasteboard.general.changeCount
        app.pressKey("c", modifierFlags: .command)
        XCTAssertTrue(one.waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(UIPasteboard.general.changeCount, before, "the line copied")
        start.click(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        app.pressKey(.escape)
        XCTAssertTrue(one.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testLinesOfTheGameOnAPCAreSelectedWithTheMouseToo() throws {
        try linesOnAPC([])
    }

    @MainActor
    func testProbeNoRemoteBar() throws {
        try linesOnAPC(["-probeNoBar", "YES"])
    }

    @MainActor
    private func linesOnAPC(_ arguments: [String]) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = launch(["-uiTestScreen", "remoteGame"] + arguments)
        let welcome = "Welcome to Fake MUD!"
        let one = app.staticTexts["1 line selected"]
        XCTAssertTrue(app.staticTexts[welcome].firstMatch.waitForExistence(timeout: 10))
        let line = app.staticTexts[welcome].firstMatch
        let start = line.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let end = line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.click(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        screenshot(app, named: "mouse-selection-pc")
        let before = UIPasteboard.general.changeCount
        app.buttons["Copy"].tap()
        XCTAssertTrue(one.waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(UIPasteboard.general.changeCount, before, "the line copied")
        start.click(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        app.buttons["Put on command line"].tap()
        XCTAssertTrue(one.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Command"].value as? String, welcome)
    }

    @MainActor
    func testTwoTapsSelectTheLinesBetweenAndCopyCopiesThem() throws {
        let app = openLookedRoom()
        openSheet(app)
        app.buttons["The Square"].tap()
        XCTAssertTrue(app.navigationBars["1 line selected"].waitForExistence(timeout: 5))
        app.buttons["Exits: north, south"].tap()
        XCTAssertTrue(app.navigationBars["3 lines selected"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[Self.fountain].isSelected)
        screenshot(app, named: "select-lines")
        try audit(app)
        // The copied text is SelectedLinesTests'. Reading it here, the app's and so another app's, waits on iOS's paste
        // prompt, which this runner in the background never answers: the count of changes and whether it holds text ask
        // no permission
        let before = UIPasteboard.general.changeCount
        app.buttons["Copy"].tap()
        XCTAssertTrue(app.navigationBars["3 lines selected"].waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(UIPasteboard.general.changeCount, before, "the lines copied")
        XCTAssertTrue(UIPasteboard.general.hasStrings)
    }

    @MainActor
    func testShareOffersTheLinesAndSelectAllTakesEveryLine() throws {
        let app = openLookedRoom()
        openSheet(app)
        app.buttons[Self.fountain].tap()
        XCTAssertTrue(app.buttons["Select all"].isEnabled)
        app.pressKey("a", modifierFlags: .command)
        let allSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false"), object: app.buttons["Select all"])
        XCTAssertEqual(XCTWaiter().wait(for: [allSelected], timeout: 5), .completed, "every line selected")
        // The first line, above the list's top until scrolled to, as the list opens at the newest and makes the rows
        // in view alone
        let first = app.buttons["Welcome to Fake MUD!"]
        for _ in 0..<3 where !first.exists { app.buttons[Self.fountain].swipeDown(velocity: .slow) }
        XCTAssertTrue(first.isSelected)
        app.buttons["Share"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10))
        screenshot(app, named: "select-lines-share")
    }

    @MainActor
    func testProbeShareRepeats() throws { shareRepeats(typed: "") }

    @MainActor
    func testProbeShareWithALine() throws { shareRepeats(typed: "xx") }

    @MainActor
    private func shareRepeats(typed: String) {
        continueAfterFailure = true
        let app = openLookedRoom(["-probeTrace"])
        if !typed.isEmpty { app.textFields["Command"].typeText(typed) }
        openSheet(app)
        for i in 0..<(typed.isEmpty ? 8 : 2) {
            app.buttons[Self.fountain].tap()
            app.pressKey("a", modifierFlags: .command)
            let allSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isEnabled == false"), object: app.buttons["Select all"])
            XCTAssertEqual(XCTWaiter().wait(for: [allSelected], timeout: 3), .completed, "time \(i)")
            app.buttons["Stop selecting"].tap()
        }
        print("TRACE", typed, app.staticTexts["trace"].firstMatch.label)
    }

    @MainActor
    func testProbeSheetOnce() throws { newestInView(["-probeOnce"]) }

    @MainActor
    func testProbeSheetTraced() throws { newestInView([]) }

    @MainActor
    private func newestInView(_ arguments: [String]) {
        continueAfterFailure = true
        let app = openLookedRoom(["-probeTrace"] + arguments)
        openSheet(app)
        XCTAssertTrue(app.buttons["Exits: north, south"].waitForExistence(timeout: 4))
        print("TRACE", arguments, app.staticTexts["trace"].firstMatch.label)
    }

    @MainActor
    func testPutOnCommandLineEditsTheLine() throws {
        let app = openLookedRoom()
        openSheet(app)
        app.buttons["The Square"].tap()
        app.buttons["Stop selecting"].tap()
        XCTAssertTrue(app.navigationBars["Select lines"].waitForExistence(timeout: 5))
        app.buttons["The Square"].tap()
        app.buttons["Put on command line"].tap()
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "The Square"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed)
    }

    @MainActor
    func testTheSheetAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = openGame(arguments)
            openSheet(app)
            app.buttons["Welcome to Fake MUD!"].tap()
            XCTAssertTrue(app.navigationBars["1 line selected"].waitForExistence(timeout: 5))
            screenshot(app, named: "select-lines-" + name)
            try audit(app)
        }
    }
}
