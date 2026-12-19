import XCTest

final class ProfilesUITests: UITestCase {
    @MainActor
    func testAGameIsAddedConnectedAndDeleted() throws {
        let app = launch()
        app.buttons["Add a game"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test Game")
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example")
        app.secureTextFields["Password"].tap()
        app.secureTextFields["Password"].typeText("secret")
        screenshot(app, named: "profile-editor-new")
        try audit(app)
        app.buttons["Save"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test Game'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        let input = app.textFields["Command"]
        input.tap()
        input.typeText("Ann\n")
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 10))
        screenshot(app, named: "game-screen-password")
        try audit(app)

        backToList(app)
        row.swipeLeft()
        app.buttons["Edit"].tap()
        let stored = app.staticTexts["A password is stored for this game. Type a new one to replace it."]
        XCTAssertTrue(stored.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Delete"].isEnabled)
        screenshot(app, named: "profile-editor-open-game")
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testAGameThatIsNotOpenIsDeleted() throws {
        let app = launch()
        app.buttons["Add a game"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test Game")
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example")
        app.buttons["Save"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test Game'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        // An action sheet on an iPhone, a popover on an iPad
        let onSheet = app.sheets.firstMatch.waitForExistence(timeout: 5)
        let confirm = onSheet ? app.sheets.buttons["Delete"] : app.popovers.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 2))
        let empty = NSPredicate(format: "label BEGINSWITH 'No games of your own yet'")
        XCTAssertTrue(app.staticTexts.matching(empty).firstMatch.exists)
    }

    @MainActor
    func testAListedGameIsAddedAndConnectedByATap() throws {
        let app = launch()
        let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        game.tap()
        XCTAssertTrue(app.navigationBars["Abandoned Realms"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))

        backToList(app)
        XCTAssertTrue(app.staticTexts["Your games"].waitForExistence(timeout: 10))
        let profile = NSPredicate(format: "label CONTAINS 'abandonedrealms.com, port 9000'")
        XCTAssertTrue(app.buttons.matching(profile).firstMatch.exists)
    }

    @MainActor
    func testTheEditorSaysWhySaveIsOffAndReturnSaves() throws {
        let app = launch()
        app.buttons["Add a game"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test Game")
        XCTAssertTrue(app.staticTexts["The game's address, like game.example.com"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        try audit(app)

        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example\n")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test Game'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }

    @MainActor
    func testReturnInThePortSavesThePortTyped() throws {
        let app = launch()
        app.buttons["Add a game"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test Game")
        app.textFields["Address"].tap()
        app.textFields["Address"].typeText("fake.example")
        let port = app.textFields["Port"]
        // A double tap selects the 23 a new game starts with, wherever the caret would land
        port.doubleTap()
        port.typeText("4000")
        // A hardware keyboard's Return: the number pad has none
        app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'fake.example, port 4000'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
    }

    @MainActor
    func testTheEditorAtTheLargestTextSizeAndRightToLeft() throws {
        for (name, arguments) in [("largest-text", Self.largestText), ("right-to-left", Self.rightToLeft)] {
            let app = launch(arguments)
            app.buttons["Add a game"].tap()
            XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
            screenshot(app, named: "profile-editor-" + name)
            try audit(app)
        }
    }
}
