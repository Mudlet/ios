import XCTest

/// Swipes too fast for more than a move or two of the finger, as a busy app gets a slower one
final class SwipeProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/swipe-trace.log")

    @MainActor
    private func swipes(_ style: String, _ arguments: [String]) {
        var app = launch(arguments)
        for velocity in [6000, 12000, 25000, 60000] {
            var hid = 0, opened = 0, nothing = 0
            for i in 0..<5 {
                let game = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'"))
                    .firstMatch
                XCTAssertTrue(game.waitForExistence(timeout: 20))
                try? Data().write(to: trace)
                game.swipeLeft(velocity: XCUIGestureVelocity(rawValue: CGFloat(velocity)))
                let hide = app.buttons["Hide"].firstMatch.waitForExistence(timeout: 2)
                let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game 1 of 1'")).firstMatch.exists
                if hide { hid += 1 } else if open { opened += 1 } else { nothing += 1 }
                let seen = (try? String(contentsOf: trace, encoding: .utf8)) ?? ""
                print("FOUND \(style) \(velocity) \(i) \(hide ? "hide" : open ? "OPENED" : "nothing") \(seen)")
                if hide || open { app = launch(arguments) }
            }
            print("FOUND \(style) \(velocity) in all: \(hid) hide, \(opened) opened, \(nothing) nothing")
        }
    }

    @MainActor
    func testListed() throws { swipes("listed", []) }
    @MainActor
    func testPlain() throws { swipes("plain", ["-rowStyle", "plain"]) }
    @MainActor
    func testGuard() throws { swipes("guard", ["-rowStyle", "guard"]) }
}
