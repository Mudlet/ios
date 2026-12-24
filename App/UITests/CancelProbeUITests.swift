import XCTest

final class CancelProbeUITests: UITestCase {
    @MainActor
    private func firsts(_ fix: String, _ how: String, escape: Bool, typed: Bool, times: Int = 5) {
        var missed = 0
        var lost = 0
        let name = "\(fix) \(how) \(escape ? "Esc" : "tap") \(typed ? "typed" : "empty")"
        for i in 1...times {
            let app = launch(Self.lastingKeyboard + ["-cancelFix", fix])
            let search = app.searchFields.firstMatch
            search.tap()
            if typed { search.typeText("achaea") }
            let shown: XCUIElement
            let close: XCUIElement
            switch how {
            case "add":
                app.pressKey("n", modifierFlags: .command)
                shown = app.textFields["Name"]
                close = app.buttons["Cancel"].firstMatch
            case "settings":
                app.pressKey(",", modifierFlags: .command)
                shown = app.navigationBars["Settings"]
                close = app.buttons["Close"].firstMatch
            default:
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About '")).firstMatch.tap()
                shown = app.buttons["Connect"].firstMatch
                close = app.buttons["Close"].firstMatch
            }
            let opened = shown.waitForExistence(timeout: 8)
            var tries = 0
            repeat {
                tries += 1
                if escape { app.pressKey(.escape) } else { close.tap() }
            } while !shown.waitForNonExistence(timeout: 4) && tries < 4
            let query = search.value as? String ?? "-"
            if tries > 1 || !opened { missed += 1 }
            if query != (typed ? "achaea" : "Search") { lost += 1 }
            print("FOUND \(name) \(i): opened \(opened), closed after \(tries), then the search holds \(query)")
        }
        print("FOUND \(name) in all: \(missed) of \(times) missed, \(lost) with other text")
    }

    @MainActor
    func testChangeAddTapEmpty() throws {
        firsts("change", "add", escape: false, typed: false)
    }

    @MainActor
    func testChangeAddTapTyped() throws {
        firsts("change", "add", escape: false, typed: true)
    }

    @MainActor
    func testChangeAddEscEmpty() throws {
        firsts("change", "add", escape: true, typed: false)
    }

    @MainActor
    func testChangeAddEscTyped() throws {
        firsts("change", "add", escape: true, typed: true)
    }

    @MainActor
    func testChangeSettingsTapEmpty() throws {
        firsts("change", "settings", escape: false, typed: false)
    }

    @MainActor
    func testChangeSettingsTapTyped() throws {
        firsts("change", "settings", escape: false, typed: true)
    }

    @MainActor
    func testChangeSettingsEscEmpty() throws {
        firsts("change", "settings", escape: true, typed: false)
    }

    @MainActor
    func testChangeSettingsEscTyped() throws {
        firsts("change", "settings", escape: true, typed: true)
    }

    @MainActor
    func testChangeInfoTapEmpty() throws {
        firsts("change", "info", escape: false, typed: false)
    }

    @MainActor
    func testChangeInfoTapTyped() throws {
        firsts("change", "info", escape: false, typed: true)
    }

    @MainActor
    func testChangeInfoEscEmpty() throws {
        firsts("change", "info", escape: true, typed: false)
    }

    @MainActor
    func testChangeInfoEscTyped() throws {
        firsts("change", "info", escape: true, typed: true)
    }

    @MainActor
    func testNoneAddEscEmpty() throws {
        firsts("none", "add", escape: true, typed: false)
    }

    @MainActor
    func testNoneSettingsTapEmpty() throws {
        firsts("none", "settings", escape: false, typed: false)
    }

    @MainActor
    func testNoneSettingsTapTyped() throws {
        firsts("none", "settings", escape: false, typed: true)
    }

    @MainActor
    func testNoneSettingsEscEmpty() throws {
        firsts("none", "settings", escape: true, typed: false)
    }

    @MainActor
    func testNoneSettingsEscTyped() throws {
        firsts("none", "settings", escape: true, typed: true)
    }

    @MainActor
    func testNoneInfoTapEmpty() throws {
        firsts("none", "info", escape: false, typed: false)
    }

    @MainActor
    func testNoneInfoTapTyped() throws {
        firsts("none", "info", escape: false, typed: true)
    }

    @MainActor
    func testNoneInfoEscEmpty() throws {
        firsts("none", "info", escape: true, typed: false)
    }

    @MainActor
    func testNoneInfoEscTyped() throws {
        firsts("none", "info", escape: true, typed: true)
    }

    @MainActor
    func testActionAddTapEmpty() throws {
        firsts("action", "add", escape: false, typed: false)
    }

    @MainActor
    func testActionAddEscTyped() throws {
        firsts("action", "add", escape: true, typed: true)
    }
}
