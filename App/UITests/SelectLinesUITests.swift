import UIKit
import XCTest

/// Selecting whole lines of the game's text, and copying, sharing them or putting them on the command line, against
/// the fake engine
final class SelectLinesUITests: UITestCase {
    private static let fountain = "A fountain splashes here. A guard watches you."

    @MainActor
    private func openGame(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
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
    private func openLookedRoom() -> XCUIApplication {
        let app = openGame()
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
    func testARightClickOnTheLinesSelectedCopiesThemAll() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = openLookedRoom()
        let three = app.staticTexts["3 lines selected"]
        drag(app, from: "The Square", to: "Exits: north, south")
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        let line = app.buttons["Copy line"]
        app.staticTexts[Self.fountain].firstMatch.rightClick()
        XCTAssertTrue(app.buttons["Make a trigger from this line"].waitForExistence(timeout: 5))
        XCTAssertFalse(line.exists)
        screenshot(app, named: "mouse-selection-menu")
        let before = UIPasteboard.general.changeCount
        // The menu's, which is over the bar's
        app.collectionViews.buttons["Copy"].firstMatch.tap()
        // The selection ends as it is copied, which a line alone would not do
        XCTAssertTrue(three.waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(UIPasteboard.general.changeCount, before, "the lines copied")

        app.staticTexts[Self.fountain].firstMatch.rightClick()
        XCTAssertTrue(line.waitForExistence(timeout: 5), "the one line's again")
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
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = launch(["-uiTestScreen", "remoteGame"])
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

    /// The sheet's keys are its own over a command half typed, which goes on once the sheet has gone
    @MainActor
    func testTheSheetsKeysTakeTheLinesOverAHalfTypedCommand() throws {
        let app = openLookedRoom()
        app.textFields["Command"].typeText("sa")
        openSheet(app)
        XCTAssertTrue(app.buttons["Select all"].isEnabled)
        app.pressKey("a", modifierFlags: .command)
        let allSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false"), object: app.buttons["Select all"])
        XCTAssertEqual(XCTWaiter().wait(for: [allSelected], timeout: 5), .completed, "every line selected")
        app.pressKey("c", modifierFlags: .command)
        XCTAssertTrue(
            app.navigationBars.buttons["Done"].waitForNonExistence(timeout: 5), "copied, which closes it")
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the command goes on")
        XCTAssertEqual(app.textFields["Command"].value as? String, "sa")
    }

    /// No binding runs under the sheet, so a key it takes from the game is the sheet's
    @MainActor
    func testTheSheetsKeysAreItsOwnThoughTheProfileBindsOne() throws {
        let app = launch(["-uiTestScreen", "gameCaretTabAndUpBound"])
        let field = app.textFields["Command"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("sa")
        openSheet(app)
        XCTAssertTrue(app.buttons["Select all"].isEnabled)
        app.pressKey("a", modifierFlags: .command)
        let allSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false"), object: app.buttons["Select all"])
        XCTAssertEqual(XCTWaiter().wait(for: [allSelected], timeout: 5), .completed, "every line selected")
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
    func testATriggerIsMadeFromTheOneLineSelected() throws {
        let app = openLookedRoom()
        openSheet(app)
        let make = app.buttons["Make a trigger"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        XCTAssertFalse(make.isEnabled, "no line is selected")
        app.buttons["The Square"].tap()
        XCTAssertTrue(make.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        app.buttons["Exits: north, south"].tap()
        XCTAssertTrue(make.wait(for: \.isEnabled, toEqual: false, timeout: 5), "three are")
        app.buttons["Stop selecting"].tap()
        app.buttons["The Square"].tap()
        XCTAssertTrue(make.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        make.tap()
        XCTAssertTrue(app.navigationBars["Make a Trigger"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Square'")).firstMatch.exists)
        screenshot(app, named: "select-lines-trigger")
    }

    @MainActor
    func testAHalfTypedCommandGoesOnAfterATriggerIsMadeFromItsSheet() throws {
        let app = openLookedRoom()
        app.textFields["Command"].typeText("sa")
        openSheet(app)
        app.buttons["The Square"].tap()
        app.buttons["Make a trigger"].tap()
        let page = app.navigationBars["Make a Trigger"]
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        // On an iPad the library's Done is beside the page
        let done = app.navigationBars.buttons["Done"]
        if !done.exists { page.buttons.element(boundBy: 0).tap() }
        tapOnceStill(done)
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: app.textFields["Command"])
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the command goes on")
        XCTAssertEqual(app.textFields["Command"].value as? String, "sa")
    }

    @MainActor
    func testATriggerIsMadeFromALineTheMouseSelected() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "an iPad's mouse")
        let app = openLookedRoom()
        let line = app.staticTexts["The Square"].firstMatch
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).click(
            forDuration: 0.2, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["1 line selected"].waitForExistence(timeout: 5))
        app.buttons["Make a trigger"].tap()
        XCTAssertTrue(app.navigationBars["Make a Trigger"].waitForExistence(timeout: 10))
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
