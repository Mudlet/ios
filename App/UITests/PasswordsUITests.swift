import XCTest

final class PasswordsUITests: UITestCase {
    @MainActor
    func testWhatTheKeyboardOffers() {
        for way in 0...6 {
            let app = launch(["-ignoreHardwareKeyboard", "YES", "-probePasswords", "\(way)"])
            app.tapUncovered(listedGame(app, "Abandoned Realms"))
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
            let command = app.textFields["Command"]
            command.tap()
            note(app, way, "before")
            command.typeText("Ann\n")
            let secret = app.secureTextFields["Password"]
            XCTAssertTrue(secret.waitForExistence(timeout: 10))
            secret.tap()
            note(app, way, "password")
            secret.typeText("secret\n")
            XCTAssertTrue(command.waitForExistence(timeout: 10))
            note(app, way, "after")
            command.typeText("look\n")
            note(app, way, "look")
            let hide = app.buttons["Hide the keyboard"]
            if hide.exists {
                hide.tap()
                sleep(1)
                command.tap()
                note(app, way, "again")
            }
            app.terminate()
        }
    }

    @MainActor
    private func note(_ app: XCUIApplication, _ way: Int, _ at: String) {
        sleep(2)
        let named = NSPredicate(format: "label CONTAINS[c] 'password'")
        let found = app.descendants(matching: .any).matching(named).allElementsBoundByIndex
            .map { "\($0.elementType.rawValue):\($0.label)" }
        print("PASSWORDS way \(way) \(at): keyboard \(app.keyboards.firstMatch.exists) \(found)")
        screenshot(app, named: "passwords-\(way)-\(at)")
    }
}
