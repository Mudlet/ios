import XCTest

final class MapUITests: UITestCase {
    @MainActor
    func testHidingTheMapInTheCornerSaysWhereToShowItAgainAndUndoes() throws {
        let app = launch(["-uiTestScreen", "mapCorner", "-toastStays", "YES"])
        // The map itself, whatever room it names
        let corner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 30), "the map in the corner, by default")
        let controls = app.buttons["Show the map's controls"]
        controls.tap()
        app.buttons["Hide the small map"].tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Small map hidden'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(corner.waitForNonExistence(timeout: 5))
        screenshot(app, named: "map-corner-hidden")
        try audit(app)
        app.buttons["Undo"].tap()
        XCTAssertTrue(corner.waitForExistence(timeout: 5), "Undo shows the map in the corner again")
        XCTAssertFalse(notice.exists)
    }

    // Its picture is as large as the console, drawn cut down to the corner: the text beside it, and Reconnect above it,
    // are not the map's
    @MainActor
    func testTheSmallMapTakesNoTapsButItsOwn() throws {
        continueAfterFailure = true
        for (name, arguments) in [("", []), ("-right-to-left", Self.rightToLeft)] {
            let app = launch(["-uiTestScreen", "mapCornerLinks"] + arguments)
            let corner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch
            XCTAssertTrue(corner.waitForExistence(timeout: 30))
            screenshot(app, named: "map-corner-links" + name)
            let map = corner.frame
            let screen = app.windows.firstMatch.frame
            XCTAssertLessThan(map.width, screen.width * 0.6, "VoiceOver's frame for it is the corner alone")
            let x = arguments.isEmpty ? map.minX - 16 : map.maxX + 16
            app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x - screen.minX, dy: map.midY - screen.minY)).tap()
            // The link sends "north", which the game takes for the name it asked for
            XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 5), "the link beside it" + name)
            let inFront = app.buttons["Map file"]
            XCTAssertFalse(inFront.exists, "a tap beside it brought the map to the front" + name)

            app.buttons["Show the map's controls"].tap()
            XCTAssertTrue(app.buttons["Hide the small map"].waitForExistence(timeout: 5), "its controls" + name)
            // Escape's own button has the name too
            app.buttons["Hide the map's controls"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Hide the small map"].waitForNonExistence(timeout: 5))
            corner.tap()
            XCTAssertTrue(inFront.waitForExistence(timeout: 10), "a tap on it" + name)
        }
        for (name, arguments) in [("", []), ("-right-to-left", Self.rightToLeft)] {
            let app = launch(["-uiTestScreen", "mapCornerDropped"] + arguments)
            let banner = app.staticTexts["Connection to Fake lost."]
            XCTAssertTrue(banner.waitForExistence(timeout: 30))
            let corner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch
            XCTAssertTrue(corner.waitForExistence(timeout: 10))
            screenshot(app, named: "map-corner-dropped" + name)
            // Where it is, as XCTest would scroll to one it finds covered
            app.buttons["Reconnect to Fake"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .tap()
            XCTAssertTrue(banner.waitForNonExistence(timeout: 5), "Reconnect above it" + name)
            XCTAssertFalse(app.buttons["Map file"].exists, "Reconnect brought the map to the front" + name)
        }
    }

    // By name from the top, as a map can have hundreds
    @MainActor
    func testTheMapsAreasReadDownFromTheFirst() throws {
        let app = launch(["-uiTestScreen", "mapDrawn"])
        let area = app.buttons["Area: Castle"]
        XCTAssertTrue(area.waitForExistence(timeout: 30))
        area.tap()
        let last = app.buttons["Village"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        screenshot(app, named: "map-areas")
        XCTAssertLessThan(app.buttons["Castle"].frame.midY, last.frame.midY)
        last.tap()
        XCTAssertTrue(app.buttons["Area: Village"].waitForExistence(timeout: 5))
    }

    // The map is black in the light appearance too, where the buttons over it are dark
    @MainActor
    func testTheMapsButtonsAreSeenOverIt() throws {
        // In front of the game, which is what the map has its black from
        let app = launch(["-uiTestScreen", "mapCorner"])
        let corner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 30))
        corner.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Map of the game"].firstMatch.waitForExistence(timeout: 10))
        screenshot(app, named: "map-buttons")
        for name in ["Zoom out of the map", "Zoom in on the map"] {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.isEnabled, name)
            // WCAG's least for an icon
            XCTAssertGreaterThanOrEqual(Self.contrast(in: button.screenshot().image), 3, name)
        }
    }

    // The room's card is laid out otherwise on a phone on its side: one made anew there would close its sheet
    @MainActor
    func testATurnLeavesTheRoomsSheetOpen() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone on its side")
        let app = launch(["-uiTestScreen", "mapCorner", "-ignoreHardwareKeyboard", "YES"])
        let toMap = app.navigationBars.buttons["Map"]
        XCTAssertTrue(toMap.waitForExistence(timeout: 30))
        toMap.tap()
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Close the room"].firstMatch.waitForExistence(timeout: 5))
        app.descendants(matching: .any)["Edit the map"].firstMatch.tap()
        let details = app.buttons["Room details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for side in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = side
            XCTAssertFalse(save.waitForNonExistence(timeout: 3), "the turn closed the room's sheet")
        }
    }

    // Its card was as high as the map had been until then, and the map with it, over the input line
    @MainActor
    func testATurnOrTheKeyboardLeavesTheMapWithACardOverTheInputLine() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone on its side")
        let app = launch(["-uiTestScreen", "mapCorner", "-ignoreHardwareKeyboard", "YES"])
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let toMap = app.navigationBars.buttons["Map"]
        XCTAssertTrue(toMap.waitForExistence(timeout: 30))
        toMap.tap()
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let close = app.buttons["Close the room"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))

        func check(_ what: String) {
            // Longer than a turn and the keyboard take
            Thread.sleep(forTimeInterval: 2)
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "map-card-\(what)"
            picture.lifetime = .keepAlways
            add(picture)
            let line = app.textFields["Command"]
            XCTAssertTrue(line.isHittable, "\(what): the input line is under the map")
            let search = app.textFields["Find a room"].frame
            XCTAssertLessThanOrEqual(search.maxY, line.frame.minY, "\(what): the search is over the input line")
            // The keyboard leaves none
            if map.exists, !map.frame.isEmpty {
                XCTAssertLessThanOrEqual(map.frame.maxY, line.frame.minY + 8, "\(what): the map is over the input line")
            }
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        check("turned")
        app.textFields["Find a room"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        check("keyboard")
        app.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        check("keyboard-gone")
        // Edited, the card stays the one it is through a turn
        app.descendants(matching: .any)["Edit the map"].firstMatch.tap()
        check("edited")
        XCUIDevice.shared.orientation = .portrait
        check("edited-upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        check("edited-turned-back")
        XCTAssertTrue(close.isHittable, "the card is still up")
    }

    // An iPad's map is larger than its controls, whose panel is then no larger than they are
    @MainActor
    func testTheSmallMapsControlsAreInAPanelAsSmallAsTheyAre() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "a phone's can be lower than its controls")
        let app = launch(["-uiTestScreen", "mapCorner"])
        let controls = app.buttons["Show the map's controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 30))
        controls.tap()
        let hide = app.buttons["Hide the small map"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        screenshot(app, named: "map-corner-controls")
        // XCTest takes a scroll view's frame from what is in it, so the panel is looked for in the picture: a strip across
        // where a panel as high as the map would have its foot, starting beside it, is all the console's one colour
        let map = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Small map of'")).firstMatch.frame
        let picture = app.screenshot().image
        let strip = CGRect(x: map.minX + 2, y: map.maxY + map.height * 0.7, width: map.width / 2, height: 40)
        // Drawn, as `cropping` gave nothing of the app's picture in run 52111760973
        let crop = UIGraphicsImageRenderer(size: strip.size).image { _ in
            picture.draw(at: CGPoint(x: -strip.minX, y: -strip.minY))
        }
        XCTAssertEqual(Self.contrast(in: crop), 1, "the panel goes on below its controls")
    }

    // A focused field has a key before the app's key commands
    @MainActor
    func testEscapeFromTheInputLineHidesTheMapsControlsFirst() throws {
        let app = launch(["-uiTestScreen", "mapCorner"])
        let controls = app.buttons["Show the map's controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 30))
        let line = app.textFields["Command"]
        line.tap()
        line.typeText("lok")
        controls.tap()
        let hide = app.buttons["Hide the small map"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the line has the focus")
        app.pressKey(.escape)
        XCTAssertTrue(hide.waitForNonExistence(timeout: 5), "Esc hides the controls")
        app.pressKey("x")
        waitForText("lokx", in: line)
    }

    @MainActor
    func testASecondTapThatDragsZoomsTheMapAboutTheFinger() throws {
        let app = launch(["-uiTestScreen", "mapDrawn", "-mapSecondTouchWithin", "60"])
        let map = app.descendants(matching: .any)["Map of the game"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        // The player's room is in the middle; a little off it, as a zoom about the very middle leaves the map following
        let finger = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 4, dy: 4))
        // The room's card: what the map says of the player's place begins the same, "Great Hall (1) in Castle"
        let hall = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Great Hall' AND label CONTAINS 'room 1'")).firstMatch
        finger.tap()
        XCTAssertTrue(hall.waitForExistence(timeout: 5), "a tap shows the room under it")
        app.buttons["Close the room"].tap()
        XCTAssertTrue(hall.waitForNonExistence(timeout: 5))

        finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: 100)))
        let moved = NSPredicate(format: "value CONTAINS 'not following you'")
        expectation(for: moved, evaluatedWith: map)
        waitForExpectations(timeout: 5)
        screenshot(app, named: "map-zoomed-by-drag")
        XCTAssertFalse(hall.exists, "the drag was no tap")
        // Still under the finger, where a pan would have taken it 100 points down
        finger.tap()
        XCTAssertTrue(hall.waitForExistence(timeout: 5), "zoomed about the finger")
    }

    @MainActor
    func testShareMapOffersItToOtherAppsAndTheMenuWorksAfter() throws {
        let app = launch(["-uiTestScreen", "mapDrawn"])
        let menu = app.buttons["Map file"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        app.buttons["Share map…"].tap()
        let apps = app.otherElements["ActivityListView"]
        XCTAssertTrue(apps.waitForExistence(timeout: 15))
        screenshot(app, named: "map-share")
        // Its own button: a drag down makes it taller on an iPhone, and on an iPad moves the app's window
        let close = app.buttons["header.closeButton"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        close.tap()
        XCTAssertTrue(apps.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Map saved"].exists, "nothing was saved where the player chose")
        XCTAssertFalse(app.staticTexts["Saving the map…"].exists)
        menu.tap()
        XCTAssertTrue(app.buttons["Share map…"].waitForExistence(timeout: 5))
    }
}
