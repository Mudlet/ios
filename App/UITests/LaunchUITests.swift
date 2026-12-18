import XCTest

final class LaunchUITests: UITestCase {
    @MainActor
    func testProfileList() throws {
        try checkScreen(named: "profile-list", ready: firstGame)
    }

    @MainActor
    func testProfileListAtTheLargestTextSize() throws {
        try checkScreen(named: "profile-list-largest-text", arguments: Self.largestText, ready: firstGame)
    }

    @MainActor
    func testProfileListInDoubleLengthStrings() throws {
        try checkScreen(named: "profile-list-double-length", arguments: Self.doubleLength, ready: firstGame)
    }

    @MainActor
    func testProfileListRightToLeft() throws {
        try checkScreen(named: "profile-list-right-to-left", arguments: Self.rightToLeft, ready: firstGame)
    }

    @MainActor
    func testListedGameDetails() throws {
        for (name, arguments) in [("", []), ("-largest-text", Self.largestText), ("-right-to-left", Self.rightToLeft)] {
            let app = launch(arguments)
            let achaea = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Achaea'")).firstMatch
            scrollTo(achaea, in: app)
            achaea.tap()
            XCTAssertTrue(app.navigationBars["Achaea"].waitForExistence(timeout: 10))
            screenshot(app, named: "listed-game-details" + name)
            try audit(app)
        }
    }

    @MainActor
    private func firstGame(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
    }
}
