import XCTest

// Probe, never merged: the map in front walked as a player would, each step a picture of the whole screen
final class MapByHandUITests: UITestCase {
    @MainActor private var app: XCUIApplication!
    private var prefix = ""
    private var count = 0

    @MainActor func testUprightUsual() throws { try walk("upright-usual", side: false, []) }
    @MainActor func testUprightLargest() throws { try walk("upright-largest", side: false, Self.largestText) }
    @MainActor func testSideUsual() throws { try walk("side-usual", side: true, []) }
    @MainActor func testSideLargest() throws { try walk("side-largest", side: true, Self.largestText) }

    @MainActor
    private func see(_ name: String) {
        count += 1
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(prefix)-\(String(format: "%02d", count))-\(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor private func rest(_ seconds: Double = 1.2) { Thread.sleep(forTimeInterval: seconds) }

    /// Drags slowly what is at that place up, a little at a time, until the middle of the element is over the input line
    @MainActor
    private func bring(_ element: XCUIElement, across x: CGFloat, under top: CGFloat) {
        var foot = app.textFields["Command"].firstMatch.frame.minY - 14
        // On its side it stays under what scrolls
        let stays = app.buttons["Walk here"].firstMatch
        if prefix.hasPrefix("side"), stays.exists { foot = min(foot, stays.frame.minY - 4) }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<14 {
            if element.exists, element.frame.midY > top + 8, element.frame.midY < foot { return }
            let up = !element.exists || element.frame.midY >= foot
            let (low, high) = (foot - 8, max(foot - 70, top + 12))
            origin.withOffset(CGVector(dx: x, dy: up ? low : high)).press(
                forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: up ? high : low)),
                withVelocity: 90, thenHoldForDuration: 0.3)
        }
        print("WALK \(prefix) not brought: \(element) exists \(element.exists)")
    }

    /// Whether the middle of it is on the screen and takes a tap
    @MainActor
    private func inSight(_ element: XCUIElement, _ what: String) {
        guard element.waitForExistence(timeout: 5) else {
            see("missing-\(what)")
            XCTFail("\(prefix): no \(what)")
            return
        }
        let screen = app.windows.firstMatch.frame
        print("WALK \(prefix) \(what) at \(element.frame) of \(screen)")
        XCTAssertTrue(
            screen.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) && element.isHittable,
            "\(prefix): \(what) out of sight at \(element.frame)")
    }

    @MainActor
    private func walk(_ name: String, side: Bool, _ arguments: [String]) throws {
        continueAfterFailure = true
        prefix = name
        app = launch(["-uiTestScreen", "mapCorner", "-ignoreHardwareKeyboard", "YES"] + arguments)
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        if side { XCUIDevice.shared.orientation = .landscapeLeft }
        rest(2)
        let toMap = app.navigationBars.buttons["Map"]
        XCTAssertTrue(toMap.waitForExistence(timeout: 30))
        toMap.tap()
        let search = app.textFields["Find a room"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        rest()
        see("map")

        // A room tapped: the player's, in the map's middle
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let close = app.buttons["Close the room"].firstMatch
        inSight(close, "close-of-a-room-tapped")
        rest()
        see("room-tapped")

        // The next by its exit
        let walkHere = app.buttons["Walk here"].firstMatch
        // The card changes sides, so where to drag it is asked each time it is at its top
        var across = close.frame.minX - 60
        let top = close.frame.minY - 10
        let kitchen = app.buttons["east: Kitchen"].firstMatch
        bring(kitchen, across: across, under: top)
        see("exits")
        inSight(kitchen, "exit")
        if kitchen.exists { kitchen.tap() }
        rest()
        if close.exists { across = close.frame.minX - 60 }
        see("room-by-its-exit")
        if !side { bring(walkHere, across: across, under: top) }
        see("walk-of-a-room-by-its-exit")
        inSight(walkHere, "walk-of-a-room-by-its-exit")
        bring(close, across: across, under: top - 20)
        if close.exists { close.tap() }
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "closed")

        // Found
        search.tap()
        rest()
        see("search")
        app.typeText("gate\n")
        rest()
        see("rooms-found")
        let gatehouse = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gatehouse'")).firstMatch
        XCTAssertTrue(gatehouse.waitForExistence(timeout: 5))
        let lineTop = app.textFields["Command"].firstMatch.frame.minY
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: min(gatehouse.frame.midY, lineTop - 8))).tap()
        rest(2)
        if close.exists { across = close.frame.minX - 60 }
        see("room-found")
        if !side { bring(walkHere, across: across, under: top) }
        see("walk-of-a-room-found")
        inSight(walkHere, "walk-of-a-room-found")
        if walkHere.exists { walkHere.tap() }
        rest(2)
        see("walked")

        // Edited
        app.descendants(matching: .any)["Edit the map"].firstMatch.tap()
        rest()
        see("edited")
        for (button, bar) in [("Room details", "Save"), ("Exits", "Cancel")] {
            let opens = app.buttons[button].firstMatch
            // Made only as it is scrolled to
            bring(opens, across: across, under: top)
            guard opens.waitForExistence(timeout: 5) else {
                see("missing-\(button)")
                XCTFail("\(prefix): no \(button)")
                continue
            }
            see("before-\(button)")
            opens.tap()
            let done = app.buttons[bar].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5), "\(prefix): \(button)'s sheet")
            rest()
            see("sheet-\(button)")
            // Turned, the sheet stays
            XCUIDevice.shared.orientation = side ? .portrait : .landscapeLeft
            rest(2)
            see("sheet-\(button)-turned")
            XCTAssertTrue(done.exists, "\(prefix): the turn closed \(button)")
            XCUIDevice.shared.orientation = side ? .landscapeLeft : .portrait
            rest(2)
            XCTAssertTrue(done.exists, "\(prefix): the turn back closed \(button)")
            let leave = app.buttons["Cancel"].firstMatch
            if leave.exists { leave.tap() } else { done.tap() }
            XCTAssertTrue(done.waitForNonExistence(timeout: 5), "\(prefix): \(button) closes")
            rest()
        }
        see("after-the-sheets")
        // The card open, turned both ways
        XCUIDevice.shared.orientation = side ? .portrait : .landscapeLeft
        rest(2)
        see("card-turned")
        XCUIDevice.shared.orientation = side ? .landscapeLeft : .portrait
        rest(2)
        see("card-turned-back")
        bring(close, across: across, under: top - 20)
        if close.exists { close.tap() }
        rest()
        see("closed")
        XCTAssertFalse(close.exists)
        toMap.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5), "the map put away")
        see("away")
    }
}
