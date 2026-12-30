import XCTest

/// A UI test that starts the app as a new install, and checks a screen in the largest text size, double-length
/// strings and right to left, each with an accessibility audit and a screenshot.
class UITestCase: XCTestCase {
    static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    static let doubleLength = ["-NSDoubleLocalizedStrings", "YES"]
    static let rightToLeft = ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// After the other arguments, as each `-key` takes the argument after it as its value
    static let reset = ["-resetForUITests", "YES"]
    /// The notifications' explanation, which a new install shows over everything, held back for the tests about
    /// something else: a launch argument sets that `UserDefaults` key for the run
    static let noNotificationsExplanation = ["-notificationsDeclined", "YES"]
    /// The game screen's tour, which a new install's first game shows over everything, likewise held back
    static let noGameTour = ["-gameTourShown", "YES"]
    /// And the feature callouts, such as the one on the game's title once two games are open
    static let noCallouts = ["-calloutsDismissed", "YES"]

    /// The fake engine and its games (MudletCoreTesting's FakeEngineControl), rather than the real one
    static let fakeEngine = ["-fakeEngine", "YES"]

    /// A hardware keyboard for as long as the app runs, which an iPad needs to keep its focus anywhere
    static let lastingKeyboard = ["-keepHardwareKeyboard", "YES"]

    /// Launches the app as a new install, on the fake engine unless `realEngine`, with the feature callouts only if
    /// `callouts`
    @MainActor
    func launch(_ arguments: [String] = [], realEngine: Bool = false, callouts: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments +=
            arguments + (realEngine ? [] : Self.fakeEngine) + Self.noNotificationsExplanation + Self.noGameTour
            + (callouts ? [] : Self.noCallouts) + Self.reset
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        return app
    }

    /// Launches the app again with what the last run kept, the engine's folder the reset made among it, but as after a
    /// clean ending (`-appRun ended`), as XCTest ends a run the way a crash does, which the launch notices would offer
    /// to report
    @MainActor
    func relaunchKeepingState(_ app: XCUIApplication) {
        app.terminate()
        app.launchArguments.removeLast(Self.reset.count)
        app.launchArguments += ["-keepUITestEngine", "YES", "-appRun", "ended"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
    }

    /// Back to the start screen from a game: the back button where the game was pushed over it, nothing where it is
    /// beside the game
    @MainActor
    func backToList(_ app: XCUIApplication) {
        // Waited for, where something over it, as iOS's offer to save a password, is still going
        if !app.startBar.exists || !app.startBar.wait(for: \.isHittable, toEqual: true, timeout: 3) {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    /// Types into a text field and waits for the field to hold it (`waitForText`)
    @MainActor
    func enter(_ text: String, in field: XCUIElement) {
        field.tap()
        field.typeText(text)
        waitForText(text, in: field)
    }

    /// What was typed can reach the field seconds after `typeText` returns, on CI's simulator: a Save tapped meanwhile
    /// saves the part that has, as "1" of "127.0.0.1" in run 51175622859
    @MainActor
    func waitForText(_ text: String, in field: XCUIElement) {
        let held = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        XCTAssertEqual(
            XCTWaiter.wait(for: [held], timeout: 30), .completed,
            "typed \(text), the field holds \(field.value ?? "nothing")")
    }

    /// Play for one of the player's games on the start screen, by its name: the large one's button, or another's row
    @MainActor
    func profileRow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        // Double length doubles the text, not the name in it
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' AND label ENDSWITH %@", name)).firstMatch
    }

    /// One of the games Mudlet lists that the player has not added, scrolled to on its page, which is opened if the
    /// player's own games show
    @MainActor
    func listedGame(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        if app.startBar.identifier.hasPrefix("My games") {
            let find = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Find a game'")).firstMatch
            scrollTo(find, in: app)
            find.tap()
            let page = app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'Find a game'"))
            XCTAssertTrue(page.firstMatch.waitForExistence(timeout: 5))
        }
        // In the list: the title of the game beside it begins with the name too
        let game = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        scrollEitherWay(to: game, in: app)
        XCTAssertTrue(game.waitForExistence(timeout: 10))
        return game
    }

    /// Swipes a row for its action and taps it, again where nothing came of the swipe: on a slow simulator an iPad once
    /// took one for a press (run 51242295027)
    @MainActor
    func swipe(_ row: XCUIElement, for action: String, in app: XCUIApplication, rightToLeft: Bool = false) {
        let button = app.buttons[action].firstMatch
        for _ in 0..<3 where !button.exists {
            if rightToLeft { row.swipeRight() } else { row.swipeLeft() }
            _ = button.waitForExistence(timeout: 3)
        }
        button.tap()
    }

    /// Opens a new game's editor from the start screen
    @MainActor
    func addAGame(_ app: XCUIApplication) {
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a game'")).firstMatch
        XCTAssertTrue(app.startBar.waitForExistence(timeout: 10))
        scrollTo(add, in: app)
        add.tap()
    }

    /// Swipes the list up until the element is on screen, as a long list makes its rows only as they come into view
    @MainActor
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        app.scrollUncovered(element, swipes: 20)
    }

    /// Taps an item of a menu once the menu has opened to its size: a tap as it grows can miss, and closes it
    @MainActor
    func tapOnceStill(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        var last = CGRect.null
        for _ in 0..<20 {
            let frame = element.frame
            if frame == last, element.isHittable { break }
            last = frame
            Thread.sleep(forTimeInterval: 0.2)
        }
        element.tap()
    }

    /// Scrolls to an element that may be above or below, as an audit, which draws the text at other sizes, leaves a
    /// list elsewhere: down to the list's foot, then back up, which meets the element before the list's top, where a
    /// swipe would drag a sheet away
    @MainActor
    func scrollEitherWay(to element: XCUIElement, in app: XCUIApplication) {
        app.scrollUncovered(element, swipes: 8)
        for _ in 0..<30 {
            guard app.uncovered(element) == nil else { return }
            app.scrolled.swipeDown(velocity: .slow)
        }
    }

    @MainActor
    func screenshot(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// The bar of the sheet that asks for a new script item's name, by its title
    @MainActor
    func question(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), title)
        return bar
    }

    /// Names a new script item in that sheet and adds it
    @MainActor
    func answer(_ app: XCUIApplication, _ title: String, with name: String) {
        let bar = question(app, title)
        let field = app.textFields["textQuestion"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        waitForText(name, in: field)
        bar.buttons["Add"].tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "added, the question goes")
    }

    /// The accessibility audit, less what the app does not decide:
    /// - text a view cuts on purpose (the listed games' summaries, their whole description a tap away; the game's last
    ///   lines in the script library, whole on the game's screen), that
    ///   scrolls in its one-line field, or that runs on past the edge of its scrolling list;
    /// - the contrast of a disabled control, which WCAG exempts, of a button, whose glass the system draws, of a list
    ///   section's heading, which iOS 26 lays on a sheet's glass, of the game's own text and its links and its scripts'
    ///   labels, in the colours the game, its scripts and Mudlet chose, and of text under or just below a translucent bar or the keyboard, under or just
    ///   above the search field floating at a list's foot (each one's crop attached, `keepsCrop`), or partly scrolled
    ///   out of its list, or on an iPad wholly, which the audit measures against the blur of the edge's effect or
    ///   against what lies beyond;
    /// - the text size of a navigation bar, which UIKit caps, and text that grows but is "partially" unsupported (the
    ///   screenshots at the largest size show it); of the main console's lines, which the app scales to the player's
    ///   text size and pinch where the audit cannot see it, as the font is not a text style's; of a script's console's
    ///   lines, in the size its scripts gave it or the player pinched it to, as on Android; and of a script's label, in
    ///   the script's pixels, as the script laid it out for them, as on the desktop and Android;
    /// - the system's unnamed elements, such as the keyboard's, a game's own name or a script's line the audit takes for
    ///   an address ("Avalon.de", "here."), and findings that name no element, which leave nothing to fix;
    /// - the hit region of the game's own lines, whose links sit inline in its text, of a script's label, as large as
    ///   the script made it, which takes the taps about a smaller one where nothing else does (`LabelTouchArea`), and on
    ///   an iPad of a search field's own buttons, on an iPhone of its "Clear text" alone, each one's crop attached, which
    ///   UIKit draws at 20 points and the app cannot size;
    /// - with `listRowsTextClipped`, "Text clipped" on a row's text the audit was seen to misread, its frame inside its
    ///   list's cell and the window, or on a bar title it was, inside its bar and clear of its buttons, each one's crop
    ///   attached to the result for a person to check (`keepsCrop`).
    /// - on an iPad, "Text clipped" on a search field's double-length prompt, `cutPrompts`, its crop attached.
    /// - with `notice`, the frame of a notice the app shows over a list, the contrast of text partly under it, which
    ///   the audit measures against the notice.
    /// - on an iPad, the contrast of `misreadContrastsOnAnIPad`, of `misreadSettingsLines` and of the script library's
    ///   rows, each only where its crop is readable, and attached.
    /// - with `atTheLargest`, the contrast of `misreadContrastsAtTheLargest`, each one's crop attached.
    /// - on an iPad, the contrast of an `unseenKey`, a button there for its keyboard shortcut alone, while nothing is drawn
    ///   where it is: its crop, attached, is one colour throughout.
    /// - with `growing`, the text size of those rows, which leave the screen as the audit draws the text larger and are
    ///   then taken for text that does not grow: only for rows a test sees grow at the largest size, in double length too
    ///   if audited in it. Anywhere on an iPhone's screen, as an audit that draws the text larger leaves the form
    ///   scrolled some way from its foot, for good, and says so of a row now and then, a pause before it or not (run
    ///   51745163400); on an iPad, low on it. Each one's crop is attached.
    /// - on an iPhone, and an iPad where it says so, with `misread`, the one finding each names, on its own element,
    ///   anywhere on the screen: only for what a test sees grow, or whole, at the largest size. Its crop is attached.
    /// Each finding is logged with its element, as the audit's own message does not name it.
    @MainActor
    func audit(
        _ app: XCUIApplication, waiving listRowsTextClipped: Bool = false, atTheLargest: Bool = false,
        under notice: CGRect = .null, growing: [LowRow] = [], misread named: [Misread] = []
    ) throws {
        // Most notices with a Dismiss go by themselves, the scripts' after 8 s, and one that goes while the audit looks
        // at it fails the test. A test of the notice itself keeps it with `-toastStays YES`
        let dismiss = app.buttons["Dismiss"].firstMatch
        if !app.launchArguments.contains("-toastStays"), dismiss.exists {
            _ = dismiss.waitForNonExistence(timeout: 20)
        }
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        let toolbars = app.toolbars.allElementsBoundByIndex.map(\.frame)
        let keyboard = app.keyboards.firstMatch
        let covers = bars + (keyboard.exists ? [keyboard.frame] : [])
        // iOS 26's search field floats over a list's foot on a phone, with the rows scrolled under its glass
        let floatingSearch = app.searchFields.allElementsBoundByIndex.filter {
            $0.exists && app.frame.contains($0.frame) && $0.frame.minY > app.frame.midY
        }
        .map(\.frame)
        let searchFields = app.searchFields.allElementsBoundByIndex.map(\.frame)
        let onAnIPad = UIDevice.current.userInterfaceIdiom == .pad
        print("audit: floating search field at", floatingSearch, "toolbars at", toolbars)
        // And blurs the rows a little way above it, its scroll edge's effect (`searchEdgeReach`), and all of them from
        // there to the screen's foot: in run 50994815631 a row under the field was in the list, and not to be seen
        func underTheSearch(_ element: XCUIElement) -> Bool {
            element.elementType != .searchField
                && floatingSearch.contains {
                    CGRect(
                        x: $0.minX, y: $0.minY - Self.searchEdgeReach, width: $0.width,
                        height: app.frame.maxY - $0.minY + Self.searchEdgeReach
                    )
                    .intersects(element.frame)
                }
        }
        func inABar(_ element: XCUIElement) -> Bool {
            bars.contains { $0.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
        }
        // iOS 26 blurs scrolled content a little way past a bar's edge
        func underACover(_ element: XCUIElement) -> Bool {
            covers.contains { $0.insetBy(dx: 0, dy: -60).intersects(element.frame) }
        }
        let scrolling = [app.collectionViews, app.scrollViews, app.tables]
        let lists = scrolling.flatMap(\.allElementsBoundByIndex).map(\.frame)
        // And the rows partly under a toolbar at a list's foot, where the audit's larger text pushes them. Not what is
        // inside one, which may be the toolbar's own
        func underAToolbar(_ element: XCUIElement) -> Bool {
            toolbars.contains { $0.intersects(element.frame) && !$0.contains(element.frame) }
        }
        // Off the screen too: a list in an iPad's column ends above the screen's foot, and a row past both is in neither
        func partlyScrolledOut(_ element: XCUIElement) -> Bool {
            lists.contains { $0.intersects(element.frame) && !$0.contains(element.frame) }
                || !app.frame.contains(element.frame)
        }
        // What is wholly out of a bar that scrolls sideways lies beside it, under what is there: another column on an
        // iPad. Its crop is of that. The very element, by its frame, as the same words may be in a list elsewhere
        func scrolledOut(_ element: XCUIElement) -> Bool {
            let frame = element.frame
            // Not by identifier, which XCTest takes no longer than 128 characters
            let words = NSPredicate(format: "label == %@", element.label)
            return scrolling.contains { lists in
                lists.containing(words).allElementsBoundByIndex.contains { list in
                    !list.frame.intersects(frame) && (list.frame.minY...list.frame.maxY).contains(frame.midY)
                        && list.descendants(matching: element.elementType).matching(words).allElementsBoundByIndex
                            .contains { $0.frame == frame }
                }
            }
        }
        func misreadPrompt(_ element: XCUIElement) -> Bool {
            onAnIPad && element.elementType == .searchField && Self.misreadPrompts.contains(element.label)
        }
        func cutPrompt(_ element: XCUIElement) -> Bool {
            onAnIPad && element.elementType == .searchField && Self.cutPrompts.contains(element.label)
        }
        let misread = (atTheLargest ? Self.misreadRowTextsAtTheLargest : Self.misreadRowTexts)
            .union(!onAnIPad ? [] : atTheLargest ? Self.misreadOnAnIPadAtTheLargest : Self.misreadOnAnIPad)
        // Where it is at the finding, not before the audit, which moved the library's rows 12 points down in run
        // 52153195899: it and its cell in one snapshot, as the rows may still move, and again where that fails or caught
        // the text at another of the audit's sizes. Of texts of the same words, the nearest
        func wholeInACell(_ element: XCUIElement) -> Bool {
            guard element.elementType == .staticText, misread.contains(element.label) else { return false }
            let label = element.label
            for _ in 0..<3 {
                let frame = element.frame
                guard let screen = try? app.snapshot() else { continue }
                var texts: [(frame: CGRect, cell: CGRect)] = []
                func collect(_ shown: any XCUIElementSnapshot, in cell: CGRect) {
                    let within = shown.elementType == .cell ? shown.frame : cell
                    if shown.elementType == .staticText, shown.label == label,
                        abs(shown.frame.width - frame.width) < 0.5, abs(shown.frame.height - frame.height) < 0.5
                    {
                        texts.append((shown.frame, within))
                    }
                    for child in shown.children { collect(child, in: within) }
                }
                collect(screen, in: .null)
                func distance(_ text: CGRect) -> CGFloat {
                    hypot(text.minX - frame.minX, text.minY - frame.minY)
                }
                if let text = texts.min(by: { distance($0.frame) < distance($1.frame) }) {
                    return screen.frame.contains(text.frame) && text.cell.contains(text.frame)
                }
            }
            print("audit: no", label, "in a snapshot")
            return false
        }
        // A room's exits, each way's word on one line: in one snapshot at the finding, about as high as the lowest of
        // them, where one broken in two would be twice that
        func wholeWay(_ element: XCUIElement) -> Bool {
            guard element.elementType == .staticText, Self.misreadWays.contains(element.label) else { return false }
            let label = element.label
            guard let screen = try? app.snapshot() else { return false }
            var ways: [String: CGRect] = [:]
            func collect(_ shown: any XCUIElementSnapshot) {
                if shown.elementType == .staticText, Self.misreadWays.contains(shown.label) {
                    ways[shown.label] = shown.frame
                }
                shown.children.forEach(collect)
            }
            collect(screen)
            guard let frame = ways[label], ways.count > 1, let line = ways.values.map(\.height).min() else {
                return false
            }
            return screen.frame.contains(frame) && frame.height < line * 1.5
        }
        let barButtons = listRowsTextClipped ? app.navigationBars.buttons.allElementsBoundByIndex.map(\.frame) : []
        func wholeInABar(_ element: XCUIElement) -> Bool {
            element.elementType == .staticText && Self.misreadBarTitles.contains(element.label)
                && bars.contains { $0.contains(element.frame) } && !barButtons.contains { $0.intersects(element.frame) }
        }
        let scripts = NSPredicate(format: "identifier IN {'Scripts', 'Scripts Scripts'}")
        let libraryBar = app.navigationBars.matching(scripts).firstMatch
        // What is under its bar, as wide
        let library =
            onAnIPad && libraryBar.exists
            ? libraryBar.frame.union(
                CGRect(x: libraryBar.frame.minX, y: app.frame.maxY, width: libraryBar.frame.width, height: 0)) : .null
        let settingsPages = app.collectionViews["settingsPages"]
        let sidebar = onAnIPad && settingsPages.exists ? settingsPages.frame : .null
        func inTheSettingsSidebar(_ element: XCUIElement) -> Bool {
            sidebar.contains(element.frame) && Self.misreadSettingsLines.contains(element.label)
        }
        func isMisread(_ element: XCUIElement, _ type: XCUIAccessibilityAuditType) -> Bool {
            named.contains { $0.type == type && $0.label == element.label && ($0.onAnIPadToo || !onAnIPad) }
        }
        // The game's last lines at the script library's foot, cut on purpose: a tap shows them whole on the game's screen
        let strip = app.buttons["gameStrip"]
        let stripFrame = strip.exists ? strip.frame : .null
        try app.performAccessibilityAuditByType { issue in
            let ignored: Bool
            if let element = issue.element {
                switch issue.auditType {
                case .textClipped:
                    ignored =
                        [.button, .textField, .secureTextField].contains(element.elementType)
                        || partlyScrolledOut(element) || stripFrame.contains(element.frame)
                        || (cutPrompt(element) && self.keepsCrop(of: element, waived: "Text clipped"))
                        || (wholeWay(element) && self.keepsCrop(of: element, waived: "Text clipped"))
                        || (listRowsTextClipped
                            && (wholeInACell(element) || wholeInABar(element) || misreadPrompt(element))
                            && self.keepsCrop(of: element, waived: "Text clipped"))
                        || (isMisread(element, .textClipped)
                            && self.keepsCrop(of: element, waived: "Text clipped"))
                case .contrast:
                    ignored =
                        !element.isEnabled || [.button, .link].contains(element.elementType) || underACover(element)
                        || ((underTheSearch(element) || underAToolbar(element))
                            && self.keepsCrop(of: element, waived: "Contrast"))
                        || partlyScrolledOut(element)
                        || (onAnIPad
                            && (Self.misreadContrastsOnAnIPad.contains(element.label) || inTheSettingsSidebar(element))
                            && app.frame.contains(element.frame)
                            && Self.isReadable(element.screenshot().image)
                            && self.keepsCrop(of: element, waived: "Contrast"))
                        || (library.contains(element.frame)
                            && Self.isAMisreadLibraryRow(element.label, crop: element.screenshot().image)
                            && self.keepsCrop(of: element, waived: "Contrast"))
                        || (onAnIPad && element.identifier == "unseenKey"
                            && Self.contrast(in: element.screenshot().image) == 1
                            && self.keepsCrop(of: element, waived: "Contrast"))
                        || (atTheLargest && Self.misreadContrastsAtTheLargest.contains { element.label.hasPrefix($0) }
                            && self.keepsCrop(of: element, waived: "Contrast"))
                        || (notice.intersects(element.frame) && !notice.contains(element.frame))
                        || Self.ownColours.contains(element.identifier)
                        || (onAnIPad && scrolledOut(element) && self.keepsCrop(of: element, waived: "Contrast"))
                case .dynamicType:
                    ignored =
                        inABar(element) || issue.compactDescription.contains("partially")
                        || Self.ownSizes.contains(element.identifier)
                        || (growing.contains { $0.isLabelled(element.label) }
                            && (!onAnIPad || element.frame.minY > app.frame.midY)
                            && self.keepsCrop(of: element, waived: "Dynamic Type"))
                        || (isMisread(element, .dynamicType)
                            && self.keepsCrop(of: element, waived: "Dynamic Type"))
                case .hitRegion:
                    ignored =
                        Self.gameText.contains(element.identifier) || element.identifier == "scriptLabel"
                        || (onAnIPad && element.elementType == .button
                            && searchFields.contains { $0.contains(element.frame) })
                        // iOS's own, 20 by 20 on an iPhone
                        || (element.elementType == .button && element.label == "Clear text"
                            && searchFields.contains { $0.contains(element.frame) }
                            && self.keepsCrop(of: element, waived: "Hit area"))
                case .sufficientElementDescription:
                    ignored =
                        Self.gameNames.contains(element.label) || underACover(element)
                        || (element.elementType == .other && element.label.isEmpty)
                default:
                    ignored = false
                }
            } else {
                ignored = true
            }
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }

    /// Text whose contrast is not the app's to choose: a section heading on a sheet's glass, the game's own text, in
    /// the console and in its scripts' windows, and a script's label, in the colours of the script's style sheet
    static let ownColours: Set<String> = ["sectionHeading", "consoleLine", "windowLine", "scriptLabel"]

    /// The game's own lines, whose links are inline in its text, as WCAG 2.5.8 exempts from a target's least size:
    /// the line is as tall as the game's font, which the player pinches to their size
    static let gameText: Set<String> = ["consoleLine", "windowLine"]

    /// Text whose size is not a text style's: the main console's, which the app scales itself, a script's console's,
    /// which the player pinches, and a script's label's
    static let ownSizes: Set<String> = ["consoleLine", "windowLine", "scriptLabel"]

    /// For audit's `misread`: a finding on the element of this whole label, which is not so
    struct Misread {
        let type: XCUIAccessibilityAuditType
        let label: String
        var onAnIPadToo = false
    }

    /// The note under an open game's Copy and Export, whole on its one line in runs 51617858430 and 51721748676.
    /// ProfilesUITests sees it whole at the largest size
    static let misreadOpenGameNote = Misread(
        type: .textClipped, label: "Close this game first: its profile is saved as it closes.")

    /// A row for audit's `growing`: its label, or a note's start, and a height it has only once its text has grown, in
    /// strings of the usual length
    struct LowRow {
        enum Kind { case heading, button, note }
        let kind: Kind
        let label: String
        let grown: CGFloat

        /// Its whole label, and that in double-length strings, which repeat it after itself
        var labels: [String] { [label, label + " " + label] }

        func isLabelled(_ text: String) -> Bool {
            kind == .note ? text.hasPrefix(label) : labels.contains(text)
        }
    }

    /// The profile editor's Copy and Export and what is under them, from the top: at the default size a heading is 40
    /// points high, a button 52, and the notes two lines and five. In an iPad's page-wide sheet the first note is one
    /// line, and two, 117 points high, once grown. The audit named "Delete" in run 50927054937,
    /// "Export" in 50962811072 and "Export to a file" in 50994332183, a different one as their places on the screen
    /// change, though all are in the styles of the rows above, which pass, and above the middle of an iPhone's the
    /// double-length "Copy Copy" in 51721748676 and "Copy settings only Copy settings only" in 51809850756.
    /// ProfileTransferUITests sees each grow, in double length too
    static let profileEditorsLowRows = [
        LowRow(kind: .heading, label: "Copy", grown: 60), LowRow(kind: .button, label: "Copy", grown: 70),
        LowRow(kind: .button, label: "Copy settings only", grown: 70),
        LowRow(kind: .note, label: "Makes a new profile", grown: 100),
        LowRow(kind: .heading, label: "Export", grown: 60), LowRow(kind: .button, label: "Export to a file", grown: 70),
        LowRow(kind: .note, label: "Saves this profile's settings", grown: 200),
        LowRow(kind: .button, label: "Delete", grown: 70),
    ]

    /// And those there only while the profile's game is open: at the default size the button is 52 points high, and a
    /// note a line of 30; on an iPad a grown note can still be one line. The audit named the button on an iPhone and
    /// the first note on an iPad in run 51285148652. ProfilesUITests sees each grow
    static let openProfileEditorsLowRows = [
        LowRow(kind: .note, label: "Close this game first", grown: 50),
        LowRow(kind: .button, label: "Close game", grown: 70),
        LowRow(kind: .note, label: "Close the game before deleting it", grown: 50),
    ]

    @MainActor
    func element(_ row: LowRow, in app: XCUIApplication) -> XCUIElement {
        switch row.kind {
        // By its identifier, as a button's own text is a static text of the same label
        case .heading:
            app.staticTexts.matching(NSPredicate(format: "identifier == 'sectionHeading' AND label IN %@", row.labels))
                .firstMatch
        case .button: app.buttons.matching(NSPredicate(format: "label IN %@", row.labels)).firstMatch
        case .note: app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", row.label)).firstMatch
        }
    }

    /// How far above the floating search field its scroll edge's effect fades the rows, in points: in run 50749902211
    /// the field's frame, at the largest size, started at 782.3, and in 50743327574 a count's text above it faded from
    /// 730 down
    static let searchEdgeReach: CGFloat = 52

    /// Lists' rows' texts the audit misreads as cut, the script library's and Workbench's first. It named one a run on
    /// each screen: "Variables" in 50692948349, then "Error Console", "Workbench", "Script editor design" and "Keys" in
    /// 50723751516, 50728773713 and 50732350331, a different one as rows were rebuilt and "Keys" again with its row's
    /// code unchanged, and once these were waived, "Experimental" and the double-length "Variables Variables" in
    /// 50749902211, and the double-length "Error Console Error Console" in 50757414099; each crop showed the text whole
    /// on one line. Then the report's buttons, "Copy" in 50801948640, "Share" in 50827705157 and "Open a GitHub issue"
    /// in 50879187557. Then the switcher's "Open another game", at one frame in each of main's full runs from
    /// 50745168191 to 50962811072, and once it was waived, the double-length "Disconnected Disconnected"
    /// in 50979810866 and "Open another game Open another game" in 50982373302, whose screenshots show each whole.
    /// Making the library's rows one element each, a bare label or no accessibility value changed only which row it
    /// named. Only these texts, each seen whole: at the largest size, where a row's text can be cut, all but
    /// `misreadRowTextsAtTheLargest` are audited in full. And a trigger's "Add Pattern", in One page and on Workbench's
    /// settings in 51094174491, whole in each crop. And the start screen's "Connected" under a game's name in
    /// 51285148652, and in double length over it in 51459022590, whose screenshots show each whole
    static let misreadRowTexts: Set<String> = [
        "Keys", "Variables", "Error Console", "Workbench", "Script editor design", "Experimental",
        "Variables Variables", "Error Console Error Console", "Share", "Copy", "Open a GitHub issue",
        "Open another game", "Disconnected Disconnected",
        "Open another game Open another game", "Add Pattern", "Connected",
        "Connected Connected",
    ]

    /// Of those, the ones seen whole at the largest size too: the report's buttons, "Copy" named in run 50946682585,
    /// whose screenshot shows all three, and "Open another game" in 50976931981, on two lines
    static let misreadRowTextsAtTheLargest: Set<String> = ["Share", "Copy", "Open a GitHub issue", "Open another game"]

    /// And on an iPad, in the library beside an item, in run 51288211091: the double-length texts of the row that picks
    /// the design, each whole in its crop, and at the largest size "Variables" on one line and "Error Console" on two,
    /// and "Keys" on one in 52095558237.
    /// And the design picked, "Current", in 51830325835 and 52080093731, and in double length in 52137398432, whole on
    /// its one line in each screenshot, as is the double-length "Keys" in 52146395962's
    static let misreadOnAnIPad: Set<String> = [
        "Script editor design Script editor design", "Workbench Workbench", "Experimental Experimental",
        "Current", "Current Current", "Keys Keys",
    ]
    static let misreadOnAnIPadAtTheLargest: Set<String> = ["Variables", "Error Console", "Keys"]

    /// The prompt of an iPad's script library's search field, which the audit names as cut beside an item: whole in
    /// run 51288211091's screenshots at each size, and in double length. And the start screen's in double length, whole
    /// in 51470238082's. And the settings' sidebar's, in 51978131195, and the Variables', whole at
    /// each size in 51993205484
    static let misreadPrompts: Set<String> = [
        "Search all scripts", "Search all scripts Search all scripts", "Search Search", "Search settings",
        "Search variable names", "Search variable names Search variable names",
    ]

    /// And one that is cut, but in double length alone: the packages', in the field iOS puts in an iPad's bar,
    /// 240 points wide, in runs 51830325835 and 52080093731. In the usual length, where the audit has it in full, it is
    /// whole
    static let cutPrompts: Set<String> = ["Search packages Search packages"]

    /// The ways of a room's exits on their buttons, and the room one leads to: the audit named others as cut in each run,
    /// at the usual size and the largest, on an iPhone and an iPad ("northwest" in 52153195899, seven of them and "Great
    /// Hall" in 52182106740), each whole in the screenshot and the crop. ScreenChecksTests' `aRoomsWaysAreEachWhole`
    /// checks that each way has the room its word needs, as one cut with an ellipsis is on one line too
    static let misreadWays: Set<String> = [
        "northwest", "north", "northeast", "west", "east", "southwest", "south", "southeast", "up", "down", "in", "out",
        "Great Hall",
    ]

    /// A listed game's name as its page's bar title, which the audit named as cut in each of main's runs from
    /// 50801948640 to 50879187557, and again in 50892607939 once the title could take a smaller size: the screenshots
    /// and the crop show it whole, at its full size and clear of the bar's buttons. And the map test's room, "Kitchen",
    /// between the doubled Cancel and Save of its sheet in 52163623885, and its exits' title in double length in
    /// 52191812113, each whole in the screenshot and the crop
    static let misreadBarTitles: Set<String> = ["Abandoned Realms", "Kitchen", "Exits of @ Exits of Kitchen"]

    /// Texts whose contrast the audit misread on an iPad: the second of Workbench's kinds, in its bar at the foot of the
    /// library, which lies beside an item there on a sidebar's glass. It named that one in each Workbench test of runs
    /// 51209245096 and 51231994220, and not on a phone; in the screenshot it is (124, 88, 13) on (252, 253, 252), 6.3:1.
    /// And in 51288211091 an item's name in its selected row, and a Recipes card's line, each black in its crop on the
    /// row's pale beige or grey. And in 51285148652 two black ones: the last game in view on the start screen's "Find a
    /// game", at the foot of its glass over a game, 17.9:1, and the double-length hint beside it, 13.1:1. Waived only
    /// while the crop's own contrast is enough (`isReadable`)
    static let misreadContrastsOnAnIPad: Set<String> = [
        "Aliases 0", "You hit", "A line starts with “You hit”", "Carrion Fields",
        "Pick a game to play it, or add one. Pick a game to play it, or add one.",
    ]

    /// And the texts of the script library's rows, there alone, beside an item: the audit names another one now and then,
    /// a count of 0 in run 52111760973 and "Variables" in double length in 52118244731, both black, 20:1 in the
    /// screenshots. Its counts too, which are numbers (`isAMisreadLibraryRow`)
    static let libraryRows = [
        "Triggers", "Aliases", "Scripts", "Timers", "Keys", "Buttons", "Variables", "Error Console",
        "Script editor design", "Current", "Experimental",
    ]

    /// Whether the audit misread the contrast of a row's text in the library: one of its own, whose crop shows it is
    /// readable. One that is faint stays a finding
    @MainActor
    static func isAMisreadLibraryRow(_ label: String, crop: @autoclosure () -> UIImage) -> Bool {
        let isARow = libraryRows.contains { label == $0 || label == $0 + " " + $0 }
        return (isARow || (!label.isEmpty && label.allSatisfy(\.isNumber))) && isReadable(crop())
    }

    /// And the line under each page's title in the settings' sidebar, there alone: in runs 51950913902 and 51969125733
    /// the audit named another one each time, black in its crop
    static let misreadSettingsLines: Set<String> = [
        "Scrollback, the game's links, new text notifications and its own wrapping",
        "The game's text colours and the sixteen ANSI colours",
        "Room and line sizes, the player's marker and the map's colours",
        "Screen reader, blank lines, captions and blinking text", "What you send and how it is sent",
        "Game protocols and secure connections", "Mute sounds and music",
        "Certificates, and what the game may install or play", "How the game's logs are written and named",
        "Workarounds for games that need them", "Text size and font, the movement pad and the map",
        "Scripts' speech while VoiceOver is on", "Game text on notifications",
    ]

    /// The starts of texts whose contrast the audit misread at the largest size: the profile editor's proxy note, named
    /// in run 51047513867 and not in 50946682585 or 50962811072, whose crop there is black on the form's grey
    /// throughout
    static let misreadContrastsAtTheLargest = ["A change to the proxy is used"]

    /// Whether the text in a picture has the contrast WCAG asks for
    static func isReadable(_ picture: UIImage) -> Bool { contrast(in: picture) >= 4.5 }

    /// The contrast, as WCAG has it, of a picture's commonest colour, a text's background, with the colour farthest
    /// from it, the middle of the text's strokes; 1 for no picture
    static func contrast(in image: UIImage) -> Double {
        guard let picture = image.cgImage,
            let context = CGContext(
                data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                bytesPerRow: picture.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 1 }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return 1 }
        func linear(_ value: UInt8) -> Double {
            let part = Double(value) / 255
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        var counts: [[UInt8]: Int] = [:]
        for at in stride(from: 0, to: picture.width * picture.height * 4, by: 4) {
            counts[[pixels[at], pixels[at + 1], pixels[at + 2]], default: 0] += 1
        }
        func luminance(_ colour: [UInt8]) -> Double {
            0.2126 * linear(colour[0]) + 0.7152 * linear(colour[1]) + 0.0722 * linear(colour[2])
        }
        guard let ground = counts.max(by: { $0.value < $1.value }).map({ luminance($0.key) }) else { return 1 }
        return counts.keys.map { colour in
            let text = luminance(colour)
            return (max(text, ground) + 0.05) / (min(text, ground) + 0.05)
        }.max() ?? 1
    }

    /// Attaches the crop of an element whose finding is waived, which a person checks it by, and waives it
    @MainActor
    private func keepsCrop(of element: XCUIElement, waived finding: String) -> Bool {
        let crop = XCTAttachment(screenshot: element.screenshot())
        crop.name = "waived \(finding): \(element.label)"
        crop.lifetime = .keepAlways
        add(crop)
        return true
    }

    /// Games' own names, and the end of a line of a script's console, the audit reads as not human-readable
    static let gameNames: Set<String> = ["Avalon.de", "here."]

    /// Opens the screen registered as `name` in the app's `UITestScreens`, over a fake engine with one game connected,
    /// and checks it as it is, at the largest text size, in double-length strings and right to left: each waits for an
    /// element whose label begins with `ready`, scrolled to at the largest size where it is `readyBelow` the screen's
    /// foot there, saves a screenshot named `name` and the variant, and is audited.
    @MainActor
    func checkScreen(
        uiTestScreen name: String, ready: String, readyBelow: Bool = false, waiving listRowsTextClipped: Bool = false
    ) throws {
        let variants = [
            ("", [String]()), ("-largest-text", Self.largestText), ("-double-length", Self.doubleLength),
            ("-right-to-left", Self.rightToLeft),
        ]
        for (variant, arguments) in variants {
            let app = XCUIApplication()
            app.launchArguments += arguments + ["-uiTestScreen", name] + Self.noGameTour + Self.noCallouts + Self.reset
            app.launch()
            let largest = variant == "-largest-text"
            let element = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", ready))
                .firstMatch
            if largest && readyBelow { scrollTo(element, in: app) }
            XCTAssertTrue(element.waitForExistence(timeout: 30), "\(name)\(variant): nothing labelled \(ready)")
            screenshot(app, named: "screen-\(name)\(variant)")
            // At the largest size, where a row's text can be cut, fewer are waived
            try audit(app, waiving: listRowsTextClipped, atTheLargest: largest)
        }
    }

    /// Launches with `arguments`, waits for a button whose label begins with `ready`, saves a screenshot named `name`
    /// and audits the screen, with `waiving` as audit's.
    @MainActor
    func checkScreen(
        named name: String, arguments: [String] = [], ready: String, waiving listRowsTextClipped: Bool = false
    ) throws {
        let app = launch(arguments)
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ready)).firstMatch
        scrollTo(button, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        screenshot(app, named: name)
        try audit(app, waiving: listRowsTextClipped)
    }
}

extension XCUIApplication {
    /// The bars over a list: navigation bars, search fields and toolbars
    @MainActor
    private var bars: [CGRect] {
        (navigationBars.allElementsBoundByIndex + searchFields.allElementsBoundByIndex
            + toolbars.allElementsBoundByIndex + buttons.matching(identifier: "gameStrip").allElementsBoundByIndex)
            .map(\.frame)
    }

    /// Where a finger reaches a list's rows: under the navigation bar and above what floats over the list's foot, as
    /// iOS 26's search field. XCTest counts a row under either as hittable, and a tap on it goes to the bar or the
    /// field
    @MainActor
    var reachable: CGRect {
        let window = windows.firstMatch.frame
        let bars = bars
        let top = bars.filter { $0.maxY < window.midY }.map(\.maxY).max() ?? window.minY
        let foot = bars.filter { $0.minY > window.midY }.map(\.minY).min() ?? window.maxY
        return CGRect(x: window.minX, y: top, width: window.width, height: min(foot, window.maxY) - top)
    }

    /// The part of the element a finger can reach, what of it is in `reachable`; nil while less than a finger's height
    /// of it is there, or of all of it, for a smaller one
    @MainActor
    func uncovered(_ element: XCUIElement) -> CGRect? {
        guard element.exists, element.isHittable else { return nil }
        let frame = element.frame
        let part = frame.intersection(reachable)
        return !part.isNull && part.height > 0 && part.height >= min(44, frame.height) ? part : nil
    }

    /// The start screen's bar, on the player's own games or on Mudlet's, in double length too
    @MainActor
    var startBar: XCUIElement {
        navigationBars.matching(
            NSPredicate(format: "identifier BEGINSWITH 'My games' OR identifier BEGINSWITH 'Find a game'")
        ).firstMatch
    }

    /// What a swipe scrolls: the app's middle, but the start screen where it is beside a game or the room for one, as
    /// on an iPad, whose middle is then not the list's
    @MainActor
    var scrolled: XCUIElement {
        let bar = startBar
        guard bar.exists, bar.isHittable, bar.frame.width < windows.firstMatch.frame.width else { return self }
        let middle = bar.frame.midX
        return collectionViews.allElementsBoundByIndex.first { $0.frame.minX < middle && middle < $0.frame.maxX }
            ?? self
    }

    /// Swipes the list until a finger can reach the element, back down a little where a swipe up took it past the
    /// top: a swipe's momentum can carry a row from under the foot to under the navigation bar, or past it
    @MainActor
    func scrollUncovered(_ element: XCUIElement, swipes: Int) {
        var seen = false
        for _ in 0..<swipes {
            guard uncovered(element) == nil else { return }
            let exists = element.exists
            // A lazy list drops a row thrown past the top, so one seen before and gone is above
            if exists ? element.frame.maxY <= reachable.minY + 44 : seen {
                scrolled.swipeDown(velocity: .slow)
            } else {
                scrolled.swipeUp()
            }
            seen = seen || exists
        }
    }

    /// A tap in the middle of the element's uncovered part, where `tap()` takes the middle of all of it on the screen
    @MainActor
    func tapUncovered(_ element: XCUIElement) {
        guard let part = uncovered(element) else {
            element.tap()
            return
        }
        coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: part.midX, dy: part.midY)).tap()
    }

    /// The audit types, each audited on its own
    static let auditTypes: [(name: String, type: XCUIAccessibilityAuditType)] = [
        ("contrast", .contrast), ("element detection", .elementDetection), ("hit region", .hitRegion),
        ("element description", .sufficientElementDescription), ("Dynamic Type", .dynamicType),
        ("clipped text", .textClipped), ("traits", .trait),
    ]

    /// The whole accessibility audit, one type at a time: XCTest gives each audit about 15 seconds, which it cannot be
    /// given more of, and a whole audit of a sheet outruns it on CI's Intel simulator ("Audit failed to complete in
    /// time"). Even alone, Dynamic Type can outrun it there on a sheet, and a second try runs out as the first did.
    /// What `.all` has beyond these names no type, and an audit for it alone runs them all again, once Dynamic Type and
    /// clipped text have redrawn and moved the page: in run 51102693144 it found an unseen button's words short of
    /// contrast. A type XCTest adds goes in `auditTypes`.
    @MainActor
    func performAccessibilityAuditByType(_ handler: ((XCUIAccessibilityAuditIssue) throws -> Bool)? = nil) throws {
        for (name, type) in Self.auditTypes {
            // Named in the log, which says which type ran out of time
            try XCTContext.runActivity(named: "Audit: \(name)") { _ in
                try performAccessibilityAudit(for: type, handler)
            }
        }
    }
}
