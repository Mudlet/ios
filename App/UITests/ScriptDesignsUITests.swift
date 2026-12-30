import XCTest

// The script editor's designs other than the current one, and the library's row that picks between them
final class ScriptDesignsUITests: UITestCase {
    // The library's own search has the key too
    @MainActor
    func testCommandFInOnePagesLuaFindsInItAndNotInTheLibrary() throws {
        let app = launch(["-uiTestScreen", "scriptsOnePage"])
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 30))
        hit.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let lua = app.textViews["Lua"]
        scrollTo(lua, in: app)
        lua.tap()
        let code = lua.value as? String
        app.pressKey("f", modifierFlags: .command)
        app.typeText("hit")
        screenshot(app, named: "one-page-find")
        XCTAssertEqual(lua.value as? String, code, "typed in the find bar")
        // Not the name, which the find may have scrolled out of the list
        XCTAssertTrue(lua.exists, "the library's search would have put its results in the list's place")
        app.pressKey("f", modifierFlags: .command)
        app.typeText("echo")
        screenshot(app, named: "one-page-find-again")
        XCTAssertEqual(lua.value as? String, code)
        XCTAssertTrue(lua.exists, "nor does it take the key from the find bar")

        // The bar may close as another field takes the cursor, or stay
        scrollEitherWay(to: name, in: app)
        name.tap()
        app.pressKey("f", modifierFlags: .command)
        app.typeText("hit")
        XCTAssertTrue(name.waitForNonExistence(timeout: 5), "from another field, the library's search")
    }

    // Else the foot stands where the keyboard was, over nothing
    @MainActor
    func testTheLibrarysFootIsAtTheBottomAfterTypingInAnItem() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "an iPad has the item beside the library")
        // Workbench's is over the search field, and that of the current design's folder at the very bottom
        for screen in ["scriptsWorkbench", "scripts"] {
            let app = launch(["-uiTestScreen", screen])
            for name in (screen == "scripts" ? ["Triggers"] : []) + ["Combat"] {
                let folder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
                XCTAssertTrue(folder.waitForExistence(timeout: 30), name)
                tapOnceStill(folder)
            }
            let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10))
            let strip = app.buttons["gameStrip"]
            XCTAssertTrue(strip.waitForExistence(timeout: 10))
            let stood = strip.frame
            tapOnceStill(item)
            let field = screen == "scripts" ? app.textFields["Name"] : app.textViews["Lua"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(item.waitForExistence(timeout: 10))
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1)
            screenshot(app, named: "\(screen)-after-typing")
            XCTAssertEqual(strip.frame, stood, screen)
        }
    }

    // As on Android: from the question Back asks, and from the page's menu, here a part's in Recipes
    @MainActor
    func testALookAtTheGameKeepsWhatWasChangedInAnItem() throws {
        try lookAtTheGame(design: "CURRENT") { app in
            let name = app.textFields["Name"]
            XCTAssertTrue(name.waitForExistence(timeout: 10))
            name.tap()
            name.typeText("!")
            app.navigationBars.buttons["Back"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["They are kept if you go back to the game."].waitForExistence(timeout: 5))
            screenshot(app, named: "script-item-leave")
        }
    }

    @MainActor
    func testALookAtTheGameFromARecipesPartKeepsWhatWasChanged() throws {
        try lookAtTheGame(design: "RECIPES") { app in
            let add = app.buttons["Add Pattern"]
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            add.tap()
            app.navigationBars.buttons["More"].firstMatch.tap()
        }
    }

    /// Adds a trigger, has `change` change it and bring up Back to the game, and finds the change there after that
    @MainActor
    private func lookAtTheGame(design: String, change: (XCUIApplication) -> Void) throws {
        let app = launch(["-scriptEditorDesign", design])
        app.tapUncovered(listedGame(app, "Abandoned Realms"))
        XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 10))
        func open(_ row: String) {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), row)
            tapOnceStill(button)
        }
        open("Scripts of")
        open("Triggers")
        app.buttons["Add"].tap()
        // The menu's, with its symbol, and not the button that is there for Command-N alone
        tapOnceStill(
            app.buttons.matching(NSPredicate(format: "label == 'New Item' AND identifier == 'bolt'")).firstMatch)
        answer(app, "New Trigger", with: "Dodge")
        change(app)
        // Not the game's last lines at the library's foot, beside the page on an iPad
        let toGame = app.buttons.matching(
            NSPredicate(format: "label == 'Back to the game' AND identifier != 'gameStrip'")
        ).firstMatch
        XCTAssertTrue(toGame.waitForExistence(timeout: 5))
        toGame.tap()
        XCTAssertTrue(app.textFields["Command"].wait(for: \.isHittable, toEqual: true, timeout: 10), "the game")

        open("Scripts of")
        open("Triggers")
        open("Dodge")
        XCTAssertTrue(app.buttons["Apply"].wait(for: \.isEnabled, toEqual: true, timeout: 10), "the change is kept")
    }

    // Mudlet's trigger folders let through only the lines their own patterns match, which many packages use
    @MainActor
    func testAFoldersOwnPatternIsOnItsPage() throws {
        let app = launch(["-uiTestScreen", "scripts"])
        func open(_ row: String) {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 30), row)
            tapOnceStill(button)
        }
        open("Triggers")
        open("Combat")
        let edit = app.buttons["Edit Folder"]
        if !edit.waitForExistence(timeout: 5) { app.navigationBars.buttons["More"].firstMatch.tap() }
        tapOnceStill(edit)
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10), "the folder's page")
        let add = app.buttons["Add Pattern"]
        XCTAssertTrue(add.exists)
        add.tap()
        let pattern = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Text to match'"))
            .firstMatch
        XCTAssertTrue(pattern.waitForExistence(timeout: 5))
        pattern.tap()
        pattern.typeText("You are fighting")
        screenshot(app, named: "script-folder")
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.buttons["Apply"].wait(for: \.isEnabled, toEqual: false, timeout: 5), "saved")
        XCTAssertEqual(pattern.value as? String, "You are fighting")
    }

    @MainActor
    func testAFoldersOwnPatternAndOptionsAreInOnePage() throws {
        let app = launch(["-uiTestScreen", "scriptsOnePage"])
        let menu = app.buttons["More for Triggers › Combat"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        menu.tap()
        tapOnceStill(app.buttons["Edit Folder"])
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5), "the folder unfolds")
        scrollTo(app.buttons["Add Pattern"], in: app)
        let more = app.buttons["More options"]
        scrollTo(more, in: app)
        more.tap()
        let passes = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Only pass matches'")).firstMatch
        scrollTo(passes, in: app)
        XCTAssertTrue(passes.exists)
    }

    @MainActor
    func testAPatternsMenuSaysWhatEachTypeMatchesAndAColourPatternThatItWantsAColour() throws {
        let app = launch(["-uiTestScreen", "scripts"])
        for row in ["Triggers", "Combat", "You hit"] {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 30), row)
            tapOnceStill(button)
        }
        let type = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pattern 1'")).firstMatch
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        scrollTo(type, in: app)
        type.tap()
        let color = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Colour trigger'")).firstMatch
        XCTAssertTrue(color.waitForExistence(timeout: 5))
        screenshot(app, named: "script-pattern-types")
        tapOnceStill(color)
        let warning = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'Pick a text or background colour'")
        ).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "with both any it does not run")
        screenshot(app, named: "script-pattern-colour")
        try audit(app, waiving: true)
    }

    @MainActor
    func testASearchSaysWhereTheTextIsAndGoesIntoAFolderItFound() throws {
        let app = launch(["-uiTestScreen", "scripts"])
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("hit")
        let hit = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'You hit' AND label CONTAINS 'Lua, line 1'")
        ).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5), "where in the trigger the text is")
        XCTAssertTrue(app.switches["You hit"].exists, "with its switch")
        screenshot(app, named: "scripts-search")
        try audit(app, waiving: true)

        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "Combat")
        let combat = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Combat' AND label CONTAINS 'Triggers'")
        ).firstMatch
        XCTAssertTrue(combat.waitForExistence(timeout: 5))
        combat.tap()
        XCTAssertTrue(app.navigationBars["Combat"].waitForExistence(timeout: 5), "the folder's items")
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
                .waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["Name"].exists, "not its page")
    }

    // The search the player was in is still there under the question, and must not take the tap
    @MainActor
    func testOneTapCancelsANewItemAskedForFromTheSearch() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbench"] + Self.lastingKeyboard)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        app.pressKey("n", modifierFlags: .command)
        let asked = question(app, "New Trigger")
        asked.buttons["Cancel"].tap()
        XCTAssertTrue(asked.waitForNonExistence(timeout: 5), "one tap on Cancel closes the question")
    }

    @MainActor
    func testWorkbenchOpensAFolderInPlaceAndItsLastRowGoesBackToTheCurrentDesign() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbench"])
        let combat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Combat'")).firstMatch
        XCTAssertTrue(combat.waitForExistence(timeout: 30), "the triggers' tree, the first kind's")
        let triggers = app.buttons["Triggers 1"]
        XCTAssertTrue(triggers.isSelected, "the triggers' button, with the one trigger not a folder")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertFalse(hit.exists, "a folder starts closed")
        combat.tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 5), "the folder opens in place")
        screenshot(app, named: "workbench-library")
        // The rows' text the audit takes for cut, shown whole: `misreadRowTexts`
        try audit(app, waiving: true)
        combat.tap()
        XCTAssertTrue(hit.waitForNonExistence(timeout: 5), "and closes again")

        app.buttons["Aliases 0"].tap()
        XCTAssertTrue(app.buttons["Aliases 0"].isSelected)
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(combat.exists)

        let design = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Script editor design'")).firstMatch
        scrollTo(design, in: app)
        XCTAssertTrue(design.label.contains("Workbench"))
        design.tap()
        let current = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Current'"))
            .firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 5), "the menu lists the designs")
        current.tap()
        XCTAssertTrue(app.buttons["Aliases 0"].waitForNonExistence(timeout: 5), "the library follows at once")
        XCTAssertTrue(design.waitForExistence(timeout: 5))
        XCTAssertTrue(design.label.contains("Current"))
    }

    @MainActor
    func testWorkbenchsItemPageHasTheLuaOnOneTabAndTheRestOnTheOther() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbench"])
        let combat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Combat'")).firstMatch
        XCTAssertTrue(combat.waitForExistence(timeout: 30))
        combat.tap()
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        hit.tap()
        let code = app.buttons["Code"]
        XCTAssertTrue(code.waitForExistence(timeout: 10), "the item's page, on Workbench's")
        XCTAssertTrue(code.isSelected, "the Lua first")
        XCTAssertTrue(app.textViews["Lua"].exists)
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Switched on'")).firstMatch.exists)
        screenshot(app, named: "workbench-item-code")
        // Beside the page on an iPad are the library's rows
        try audit(app, waiving: true)

        app.buttons["Settings"].tap()
        let on = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Switched on'")).firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5), "the rest on the other tab")
        XCTAssertFalse(app.textViews["Lua"].exists)
        let name = app.textFields["Name"]
        XCTAssertTrue(name.exists)
        screenshot(app, named: "workbench-item-settings")
        try audit(app, waiving: true)

        XCTAssertFalse(app.buttons["Apply"].isEnabled)
        name.tap()
        name.typeText("!")
        XCTAssertTrue(app.buttons["Apply"].isEnabled, "the settings' change is the item's draft")
        app.buttons["Code"].tap()
        XCTAssertTrue(app.textViews["Lua"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard went with its field")
        XCTAssertTrue(app.buttons["Apply"].isEnabled, "one draft for both tabs")

        app.buttons["Settings"].tap()
        // Not the game's last lines at the library's foot, beside the page on an iPad, whose button is called the same
        let toGame = app.buttons.matching(
            NSPredicate(format: "label == 'Back to the game' AND identifier != 'gameStrip'")
        ).firstMatch
        scrollTo(toGame, in: app)
        XCTAssertTrue(toGame.isEnabled, "the way out that keeps the draft")
    }

    // The list would otherwise take away a row that is still there
    @MainActor
    func testTheOnlyPatternDeletedLeavesARowToTypeIn() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbenchItem"])
        app.buttons["Settings"].tap()
        let pattern = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Text to match' AND elementType IN {49, 52}")
        ).firstMatch
        XCTAssertTrue(pattern.waitForExistence(timeout: 30))
        XCTAssertEqual(pattern.value as? String, "You hit")
        pattern.swipeLeft()
        // The swipe's, over the item's own Delete further down
        let delete = app.buttons.matching(identifier: "Delete").allElementsBoundByIndex.min {
            $0.frame.minY < $1.frame.minY
        }
        try XCTUnwrap(delete).tap()
        let emptied = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != 'You hit' AND isHittable == true"), object: pattern)
        XCTAssertEqual(XCTWaiter.wait(for: [emptied], timeout: 5), .completed, "\(pattern.value ?? "none")")
        screenshot(app, named: "only-pattern-deleted")
        pattern.tap()
        pattern.typeText("You miss")
        waitForText("You miss", in: pattern)
    }

    @MainActor
    func testWorkbenchSaysWhatIsWrongWithTheLuaOverBothTabsAndGoesToItsLine() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbenchItem"])
        let lua = app.textViews["Lua"]
        XCTAssertTrue(lua.waitForExistence(timeout: 30))
        lua.tap()
        lua.typeText("(")
        app.buttons["Apply"].tap()
        let problem = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Line 1 has a mistake'"))
            .firstMatch
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the player types on")
        app.buttons["Settings"].tap()
        XCTAssertTrue(lua.waitForNonExistence(timeout: 5))
        XCTAssertTrue(problem.isHittable, "over the other tab too")
        screenshot(app, named: "workbench-item-problem")
        try audit(app, waiving: true)
        app.buttons["Go to line 1"].tap()
        XCTAssertTrue(lua.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the field has the focus")
    }

    // The keyboard leaves a phone on its side little: an alert with a field in it is cut there, its buttons under the keys
    @MainActor
    func testANewItemsNameIsTypedAtTheLargestTextOnItsSideAndKeptThroughATurn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "a phone on its side")
        let app = launch(["-uiTestScreen", "scripts", "-ignoreHardwareKeyboard", "YES"] + Self.largestText)
        let aliases = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Aliases'")).firstMatch
        XCTAssertTrue(aliases.waitForExistence(timeout: 30))
        tapOnceStill(aliases)
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        for (name, turns) in [("Look about", true), ("Look again", false)] {
            tapOnceStill(app.navigationBars.buttons["Add"].firstMatch)
            // The menu's, with its symbol, and not the button that is there for Command-N alone
            tapOnceStill(
                app.buttons.matching(
                    NSPredicate(format: "label == 'New Item' AND identifier == 'arrow.right.circle'")
                ).firstMatch)
            let bar = question(app, "New Alias")
            let field = app.textFields["textQuestion"]
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the field has the keyboard")
            field.typeText(name)
            waitForText(name, in: field)
            // Longer than a turn and the keyboard take
            Thread.sleep(forTimeInterval: 2)
            see("new-alias-on-its-side")
            XCTAssertTrue(field.isHittable, "the field is in sight over the keyboard")
            XCTAssertTrue(bar.buttons["Add"].isHittable, "and so is Add")
            if turns {
                XCUIDevice.shared.orientation = .portrait
                Thread.sleep(forTimeInterval: 2)
                see("new-alias-turned-upright")
                XCTAssertEqual(field.value as? String, name, "kept through the turn")
                XCUIDevice.shared.orientation = .landscapeLeft
                Thread.sleep(forTimeInterval: 2)
            }
            bar.buttons["Add"].tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "added, the question goes")
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10), "its page opens")
            app.navigationBars[name].buttons.firstMatch.tap()
        }
    }

    /// A picture of the whole screen, which the app's own is only half of on its side
    @MainActor
    private func see(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    func testANewToolbarAndMenuAreCalledSoAndNamedSo() throws {
        let app = launch(["-uiTestScreen", "scripts"])
        let buttons = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buttons'")).firstMatch
        XCTAssertTrue(buttons.waitForExistence(timeout: 30))
        tapOnceStill(buttons)
        tapOnceStill(app.navigationBars.buttons["New Toolbar"].firstMatch)
        let toolbar = question(app, "New Toolbar")
        screenshot(app, named: "new-toolbar")
        try audit(app)
        toolbar.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["New toolbar"].waitForExistence(timeout: 10), "named so where given no name")
        app.navigationBars.buttons["Add"].firstMatch.tap()
        tapOnceStill(
            app.buttons.matching(NSPredicate(format: "label == 'New Menu' AND identifier == 'folder.badge.plus'"))
                .firstMatch)
        let menu = question(app, "New Menu")
        menu.buttons["Cancel"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["Add"].firstMatch.tap()
        tapOnceStill(
            app.buttons.matching(
                NSPredicate(format: "label == 'New Item' AND identifier == %@", "button.horizontal")
            ).firstMatch)
        _ = question(app, "New Button")
        screenshot(app, named: "new-button")
    }

    @MainActor
    func testAnErrorOpensItsLineInTheCurrentDesign() throws { try openTheErrorsLine(design: "") }

    @MainActor
    func testAnErrorOpensItsLineInWorkbench() throws { try openTheErrorsLine(design: "Workbench") }

    @MainActor
    func testAnErrorOpensItsLineInOnePage() throws { try openTheErrorsLine(design: "OnePage") }

    @MainActor
    func testAnErrorOpensItsLineInRecipes() throws { try openTheErrorsLine(design: "Recipes") }

    /// Opens an error of line 30 of 40 from the error console: the cursor is there, and the line over the keys
    @MainActor
    private func openTheErrorsLine(design: String) throws {
        let app = launch(["-uiTestScreen", "scriptsErrors\(design)"])
        for row in ["Error Console", "Error at"] {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 30), row)
            tapOnceStill(button)
        }
        let lua = app.textViews["Lua"]
        XCTAssertTrue(lua.waitForExistence(timeout: 10), "the Lua is on the screen")
        let bracket = app.buttons["("]
        XCTAssertTrue(bracket.waitForExistence(timeout: 10), "the Lua has the cursor")
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "error-line-\(design)")
        XCTAssertTrue(cursorShows(app, in: lua, over: bracket), "the cursor is in view, over the keys")
        app.typeText("x")
        let lines = (lua.value as? String ?? "").components(separatedBy: "\n")
        XCTAssertEqual(lines.dropFirst(29).first, "xecho('line 30')", "the cursor is on the line")
        guard design == "OnePage" else { return }
        // The item is unfolded, and its Lua there, as another error of it opens
        app.swipeDown()
        scrollEitherWay(to: app.buttons["Error Console"], in: app)
        for row in ["Error Console", "Error at"] {
            tapOnceStill(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch)
        }
        XCTAssertTrue(bracket.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        screenshot(app, named: "error-line-again")
        XCTAssertTrue(cursorShows(app, in: lua, over: bracket), "and again")
    }

    /// Whether the Lua's cursor is drawn between the title bar and keys, in one of a few pictures as it blinks: a frame
    /// says nothing of what lies over it. It is the one upright line there in a colour, as the text and its numbers are
    /// grey. Only the Lua's own left edge is looked at: an iPad has the list at the screen's, its icons in colour
    @MainActor
    private func cursorShows(_ app: XCUIApplication, in lua: XCUIElement, over keys: XCUIElement) -> Bool {
        let bar = app.navigationBars.firstMatch.frame.maxY
        let foot = keys.frame.minY
        let left = lua.frame.minX
        for _ in 0..<8 {
            let picture = app.screenshot().image
            guard let image = picture.cgImage else { return false }
            let scale = CGFloat(image.height) / app.frame.height
            let part = CGRect(
                x: left * scale, y: bar * scale, width: 120 * scale, height: (foot - bar) * scale
            ).integral
            guard let crop = image.cropping(to: part),
                let context = CGContext(
                    data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
            for x in 0..<crop.width {
                var run = 0
                for y in 0..<crop.height {
                    let at = (y * crop.width + x) * 4
                    let colour = [pixels[at], pixels[at + 1], pixels[at + 2]]
                    run = colour.max()! - colour.min()! > 60 ? run + 1 : 0
                    if CGFloat(run) >= 15 * scale { return true }
                }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return false
    }

    @MainActor
    func testLuaWithAMistakeSaysSoOnceOnItsPage() throws {
        let app = launch(["-uiTestScreen", "scripts", "-toastStays", "YES"])
        for name in ["Triggers", "Combat", "You hit"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            tapOnceStill(row)
        }
        let lua = app.textViews["Lua"]
        scrollTo(lua, in: app)
        lua.tap()
        lua.typeText("(")
        app.buttons["Apply"].tap()
        // Mudlet's own words of it would be on the page too
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "')' expected"))
        XCTAssertTrue(said.firstMatch.waitForExistence(timeout: 5))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        screenshot(app, named: "lua-mistake")
        XCTAssertTrue(app.staticTexts["Saved “You hit”, but line 1 has a mistake"].exists)
        // An iPad has the list beside the page, where the item's row says it too, once
        let page = lua.frame.minX
        let onPage = said.allElementsBoundByIndex.filter { $0.frame.midX > page }
        XCTAssertEqual(onPage.count, 1, onPage.map(\.label).joined(separator: " | "))
        XCTAssertLessThanOrEqual(said.count - onPage.count, 1, "once in the list")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        // Beside the item on an iPad
        if !row.exists { app.navigationBars.buttons.firstMatch.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        screenshot(app, named: "lua-mistake-row")
        XCTAssertFalse(row.label.contains("[string"), row.label)
        XCTAssertTrue(row.label.contains("Line 1"), row.label)
    }

    /// The one audit of the library's notice, which `audit` elsewhere waits to see gone
    @MainActor
    func testTheSavedNoticeOverTheLibrary() throws {
        let app = launch(["-uiTestScreen", "scriptsWorkbenchItem", "-toastStays", "YES"])
        let lua = app.textViews["Lua"]
        XCTAssertTrue(lua.waitForExistence(timeout: 30))
        lua.tap()
        lua.typeText(" ")
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.staticTexts["Saved “You hit”"].waitForExistence(timeout: 5))
        // Over the item's settings, the audit measures the row wholly behind the notice too. The library has none there.
        // An iPad has the item beside it, with none behind the notice either
        let back = app.navigationBars.buttons["Scripts"]
        if back.exists {
            back.tap()
            XCTAssertTrue(lua.waitForNonExistence(timeout: 5))
        }
        screenshot(app, named: "workbench-saved")
        try audit(app, waiving: true)
        XCTAssertTrue(app.buttons["Undo"].exists, "there for the whole of the audit")
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForNonExistence(timeout: 5))
    }

    /// The audit takes these for cut in the folders' list, where each one's crop and the screen show it whole (runs
    /// 52103695014, 52110453989 and 52115565103, and on an iPad 52137398432)
    private static let misreadFolders = [
        "Combat", "synced",
        "In a module. Mudlet forgets changes there when the game is next opened, unless the module is synced.",
    ].map { Misread(type: .textClipped, label: $0, onAnIPadToo: true) }

    // A touch held on a row, in the current design and in Workbench, whose rows are the ones that open in place
    @MainActor
    func testAnItemMovesByTheMenuATouchHeldOpens() throws {
        for (screen, name) in [("scriptsMovesFolder", "current"), ("scriptsWorkbenchMoves", "workbench")] {
            let app = launch(["-uiTestScreen", screen])
            func row(_ name: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            }
            XCTAssertTrue(row("Wave").waitForExistence(timeout: 30))
            row("Wave").press(forDuration: 1)
            let up = app.buttons["Move Up"]
            XCTAssertTrue(up.waitForExistence(timeout: 5))
            screenshot(app, named: "moves-\(name)-menu")
            up.tap()
            XCTAssertTrue(app.staticTexts["“Wave” is now 2 of 5 at the top level"].waitForExistence(timeout: 5))
            XCTAssertLessThan(row("Wave").frame.minY, row("Greet").frame.minY)

            // A module's says why it has none
            row("synced").press(forDuration: 1)
            XCTAssertTrue(
                app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'A module'"))
                    .firstMatch.waitForExistence(timeout: 5))
            screenshot(app, named: "moves-\(name)-module")
            XCTAssertFalse(up.exists)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            XCTAssertTrue(
                app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'A module'"))
                    .firstMatch.waitForNonExistence(timeout: 5))

            row("shared").press(forDuration: 1)
            app.buttons["Move to…"].tap()
            XCTAssertTrue(app.navigationBars["Move “shared”"].waitForExistence(timeout: 5))
            screenshot(app, named: "moves-\(name)-folders")
            if screen == "scriptsMovesFolder" { try audit(app, misread: Self.misreadFolders) }
            app.buttons["Combat"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Moved “shared” into “Combat”"].waitForExistence(timeout: 5))
        }
    }

    // The unfolded item's Move, and that its folder shows where it went
    @MainActor
    func testAnItemsPageMovesIt() throws {
        let app = launch(["-uiTestScreen", "scriptsOnePageMoves"])
        let wave = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wave'")).firstMatch
        XCTAssertTrue(wave.waitForExistence(timeout: 30))
        wave.tap()
        let move = app.buttons["Move"]
        scrollTo(move, in: app)
        move.tap()
        XCTAssertTrue(app.buttons["Move Up"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Move Down"].isEnabled, "the last item, though folders are listed after it")
        screenshot(app, named: "moves-one-page-menu")
        app.buttons["Move to…"].tap()
        app.buttons["Combat"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Moved “Wave” into “Combat”"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5), "unfolded where it went")
        screenshot(app, named: "moves-one-page-moved")

        app.terminate()
        let current = launch(["-uiTestScreen", "scriptsMovesFolder"])
        let greet = current.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Greet'")).firstMatch
        XCTAssertTrue(greet.waitForExistence(timeout: 30))
        greet.tap()
        XCTAssertTrue(current.textFields["Name"].waitForExistence(timeout: 10))
        current.navigationBars.buttons.matching(NSPredicate(format: "label == 'More'")).firstMatch.tap()
        XCTAssertTrue(current.buttons["Move Down"].waitForExistence(timeout: 5))
        screenshot(current, named: "moves-page-menu")
        current.buttons["Move Down"].tap()
        XCTAssertTrue(current.staticTexts["“Greet” is now 3 of 5 at the top level"].waitForExistence(timeout: 5))
    }

    // A tap puts the cursor before the 0 there, where a 2 made 20
    @MainActor
    func testATimersTimeIsWhatIsTyped() throws {
        let app = launch(["-uiTestScreen", "scripts"])
        let timers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Timers'")).firstMatch
        XCTAssertTrue(timers.waitForExistence(timeout: 30))
        timers.tap()
        app.buttons["Add"].tap()
        // The menu's, with its symbol, and not the button that is there for Command-N alone
        let item = app.buttons.matching(NSPredicate(format: "label == 'New Item' AND identifier == 'timer'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        answer(app, "New Timer", with: "Tick")
        let seconds = app.textFields["Seconds"]
        XCTAssertTrue(seconds.waitForExistence(timeout: 10))
        seconds.tap()
        seconds.typeText("2")
        waitForText("2", in: seconds)
        // An iPad's number pad floats over the rows above the field; a tap outside it puts it away
        func showAgain(_ field: XCUIElement) {
            guard UIDevice.current.userInterfaceIdiom == .pad, !field.isHittable else { return }
            // At a point, as nothing but the pad is hittable while it is there
            app.staticTexts["Command"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 5), .completed, "the number pad stayed over it")
        }
        let minutes = app.textFields["Minutes"]
        showAgain(minutes)
        minutes.tap()
        minutes.typeText("15")
        waitForText("15", in: minutes)
        // Come back to, it is replaced whole
        showAgain(seconds)
        seconds.tap()
        seconds.typeText("30")
        waitForText("30", in: seconds)
        screenshot(app, named: "timer-time")
    }

    @MainActor
    func testWorkbenchsItemPage() throws {
        try checkScreen(uiTestScreen: "scriptsWorkbenchItem", ready: "Lua", waiving: true)
    }

    @MainActor
    func testOnePageUnfoldsAnItemWhereItIsAndFoldingItAppliesIt() throws {
        let app = launch(["-uiTestScreen", "scriptsOnePage"])
        let heading = app.buttons["Triggers › Combat"]
        XCTAssertTrue(heading.waitForExistence(timeout: 30), "a folder is a heading")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertTrue(hit.exists, "with the item in it under it")
        screenshot(app, named: "one-page-library")
        try audit(app, waiving: true)
        scrollEitherWay(to: heading, in: app)
        heading.tap()
        XCTAssertTrue(hit.waitForNonExistence(timeout: 5), "a tap hides what is under it")
        heading.tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 5))

        hit.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "the item unfolds in the list")
        XCTAssertFalse(app.navigationBars.buttons["Apply"].exists)
        screenshot(app, named: "one-page-item")
        try audit(app, waiving: true)
        scrollEitherWay(to: name, in: app)
        name.tap()
        name.typeText("s")
        let lua = app.textViews["Lua"]
        scrollTo(lua, in: app)
        let code = lua.value as? String
        lua.tap()
        lua.typeText("(")
        app.pressKey("s", modifierFlags: .command)
        // Undo at once, as it goes with its notice after 8 s, which a slow simulator can take over one more look
        XCTAssertTrue(
            app.staticTexts["Saved “You hits”, but line 1 has a mistake"].waitForExistence(timeout: 5),
            "which applied it, with Undo offered")
        app.buttons["Undo"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5), "folded")
        let renamed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hits'")).firstMatch
        XCTAssertTrue(renamed.waitForNonExistence(timeout: 5), "undone")
        XCTAssertTrue(hit.exists)
        let problem = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'You hit' AND label CONTAINS 'Line 1 has a mistake'")
        ).firstMatch
        XCTAssertTrue(problem.waitForNonExistence(timeout: 5), "and nothing is wrong with its Lua")

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("hit")
        // Not the folder's heading, there until the results take the list's place
        let found = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'You hit' AND label CONTAINS 'Triggers › Combat'")
        )
        .firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 5))
        found.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5), "what the search found unfolds in the list")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "and the search is over")

        scrollTo(lua, in: app)
        XCTAssertEqual(lua.value as? String, code, "Undo took its Lua back too")
        lua.tap()
        lua.typeText("(")
        app.pressKey("s", modifierFlags: .command)
        XCTAssertTrue(problem.waitForExistence(timeout: 30), "its row says what is wrong with its Lua")
        screenshot(app, named: "one-page-folded")
    }

    // The page made room for the keyboard and not for the keys over it, which the line typed in and the notice came under
    @MainActor
    func testTheLuasLineAndTheNoticeAreOverTheKeys() throws {
        let app = launch(["-uiTestScreen", "scripts", "-toastStays", "YES"])
        for name in ["Triggers", "Combat", "You hit"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30))
            row.tap()
        }
        let lua = app.textViews["Lua"]
        scrollTo(lua, in: app)
        lua.tap()
        let bracket = app.buttons["("]
        XCTAssertTrue(bracket.waitForExistence(timeout: 10))
        lua.typeText(" ")
        screenshot(app, named: "lua-over-the-keys")
        // Its one line, under the field's inset
        XCTAssertLessThanOrEqual(lua.frame.minY + 28, bracket.frame.minY, "the line typed in is over the keys")

        app.buttons["Apply"].tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        screenshot(app, named: "lua-saved-over-the-keys")
        XCTAssertLessThanOrEqual(undo.frame.maxY, bracket.frame.minY + 1, "and so is the notice")
        XCTAssertTrue(undo.isHittable)
    }

    @MainActor
    func testRecipesLeadsANewItemThroughItsPartsAndItsOverviewAppliesThem() throws {
        let app = launch(["-uiTestScreen", "scriptsRecipes"])
        let combat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Combat'")).firstMatch
        XCTAssertTrue(combat.waitForExistence(timeout: 30), "the triggers' cards, the first kind's")
        combat.tap()
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You hit'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "a folder opens as a page")
        XCTAssertTrue(hit.label.contains("A line starts with “You hit”"), hit.label)
        XCTAssertTrue(hit.label.contains("Run its Lua (1 line)"), hit.label)
        screenshot(app, named: "recipes-folder")
        try audit(app, waiving: true)

        app.buttons["Add"].tap()
        // The menu's, with its symbol, and not the button that is there for Command-N alone
        let item = app.buttons.matching(NSPredicate(format: "label == 'New Item' AND identifier == 'bolt'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        answer(app, "New Trigger", with: "Dodge")
        XCTAssertTrue(
            app.staticTexts["Part 1 of 3"].waitForExistence(timeout: 10), "a new item opens on its first part")
        // Its first pattern is ready to be typed in, though it has none yet: a field that grows down, which XCTest may
        // take for a text view
        let pattern = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Text to match' AND elementType IN {49, 52}")
        ).firstMatch
        XCTAssertTrue(pattern.waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars.buttons["Apply"].isEnabled, "which is no change until it is")
        pattern.tap()
        pattern.typeText("You dodge")
        screenshot(app, named: "recipes-when")
        let then = app.buttons["Next: Then"]
        scrollTo(then, in: app)
        then.tap()
        XCTAssertTrue(app.staticTexts["Part 2 of 3"].waitForExistence(timeout: 10))
        try audit(app)
        // By its name, as the page's menu may come before it
        app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
            .firstMatch.tap()
        let when = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'When'")).firstMatch
        XCTAssertTrue(when.waitForExistence(timeout: 10), "Back goes to the overview, not to the part before")
        XCTAssertTrue(when.label.contains("A line has “You dodge”"), when.label)
        screenshot(app, named: "recipes-overview")
        try audit(app)
        let apply = app.buttons["Apply"]
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        XCTAssertFalse(apply.isEnabled)
    }
}
