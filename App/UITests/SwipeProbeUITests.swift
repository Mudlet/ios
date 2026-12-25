import XCTest

/// The hide test's own first steps, each time a run of its own
final class SwipeProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/swipe-trace.log")

    @MainActor
    private func firstSwipe(_ name: String, _ arguments: [String]) {
        let app = launch(arguments)
        let game = listedGame(app, "Abandoned Realms")
        try? Data().write(to: trace)
        let button = app.buttons["Hide"].firstMatch
        guard !button.exists else { return }
        let stall = URL(fileURLWithPath: "/tmp/swipe-stall")
        try? Data().write(to: stall)
        game.swipeLeft()
        try? FileManager.default.removeItem(at: stall)
        let hide = button.waitForExistence(timeout: 3)
        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game 1 of 1'")).firstMatch.exists
        let seen = (try? String(contentsOf: trace, encoding: .utf8)) ?? ""
        print("FOUND \(name) \(hide ? "hide" : open ? "OPENED" : "nothing") \(seen)")
    }

    @MainActor
    func testFirstSwipeListed() throws { firstSwipe("listed", []) }
    @MainActor
    func testFirstSwipeGuard() throws { firstSwipe("guard", ["-rowStyle", "guard"]) }
    @MainActor
    func testFirstSwipePlain() throws { firstSwipe("plain", ["-rowStyle", "plain"]) }
}
