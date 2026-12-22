import XCTest

final class LaunchUITests: UITestCase {
    private static let firstGame = "Abandoned Realms"

    // A new install explains why it would notify before iOS asks, as Android does, and Not now is the last of it. It
    // needs a simulator that never answered iOS's own prompt, as on CI's fresh runner: the reset leaves iOS's answer,
    // and a UI test can neither read nor reset it
    @MainActor
    func testNotificationsAreExplainedOnceUntilNotNow() throws {
        let app = XCUIApplication()
        app.launchArguments += Self.fakeEngine + Self.reset
        app.launch()
        let alert = app.alerts["Allow notifications?"]
        XCTAssertTrue(
            alert.waitForExistence(timeout: 30), "no explanation: has this simulator answered iOS's prompt before?")
        screenshot(app, named: "notifications-explained")
        try audit(app)
        alert.buttons["Not now"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        relaunchKeepingState(app)
        XCTAssertFalse(app.alerts["Allow notifications?"].waitForExistence(timeout: 5))
    }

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
        // Its title, which the audit takes for cut, shown whole: `misreadBarTitles`
        try checkScreen(
            named: "profile-list-double-length", arguments: Self.doubleLength, ready: Self.firstGame, waiving: true)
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
            // Its end, as double length reads "About @ About Achaea": it doubles the text, not the name in it
            let achaea = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'About Achaea'")).firstMatch
            scrollTo(achaea, in: app)
            achaea.tap()
            XCTAssertTrue(app.navigationBars["Achaea"].waitForExistence(timeout: 10))
            screenshot(app, named: "listed-game-details" + name)
            try audit(app)
        }
    }
}
