import XCTest

final class LaunchUITests: UITestCase {
    private static let firstGame = "Abandoned Realms"

    @MainActor
    func testProfileList() throws {
        try checkScreen(named: "profile-list", ready: Self.firstGame)
    }

    @MainActor
    func testProfileListAtTheLargestTextSize() throws {
        try checkScreen(named: "profile-list-largest-text", arguments: Self.largestText, ready: Self.firstGame)
    }

    @MainActor
    func testProfileListInDoubleLengthStrings() throws {
        try checkScreen(named: "profile-list-double-length", arguments: Self.doubleLength, ready: Self.firstGame)
    }

    @MainActor
    func testProfileListRightToLeft() throws {
        try checkScreen(named: "profile-list-right-to-left", arguments: Self.rightToLeft, ready: Self.firstGame)
    }

    @MainActor
    func testListedGameDetails() throws {
        let variants = [
            ("", []), ("-largest-text", Self.largestText), ("-double-length", Self.doubleLength),
            ("-right-to-left", Self.rightToLeft),
        ]
        for (name, arguments) in variants {
            let app = launch(arguments)
            // Double length repeats the whole label, so its start is what stays
            let achaea = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Achaea'")).firstMatch
            scrollTo(achaea, in: app)
            achaea.tap()
            XCTAssertTrue(app.navigationBars["Achaea"].waitForExistence(timeout: 10))
            screenshot(app, named: "listed-game-details" + name)
            try audit(app)
        }
    }
}
