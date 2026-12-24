import XCTest

/// The first swipe on a game after a start, with the row's button as before #419 and as it is, turn about
final class SwipeProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/swipe-trace.log")

    @MainActor
    private func firstSwipes(_ round: Int) {
        for i in 0..<8 {
            let style = (i + round) % 2 == 0 ? "plain" : "listed"
            let app = launch(["-rowStyle", style])
            let game = listedGame(app, "Abandoned Realms")
            _ = app.buttons["Hide"].firstMatch.exists
            try? Data().write(to: trace)
            game.swipeLeft()
            let hide = app.buttons["Hide"].firstMatch.waitForExistence(timeout: 3)
            let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game 1 of 1'")).firstMatch.exists
            var first = 0.0
            let lines = ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n").map { line in
                let parts = line.split(separator: " ")
                let time = Double(parts.first ?? "") ?? 0
                if first == 0 { first = time }
                return "\(Int((time - first) * 1000))ms:\(parts.last ?? "")"
            }
            print("FOUND \(style) \(hide ? "hide" : open ? "OPENED" : "nothing") \(lines.joined(separator: " "))")
        }
    }

    @MainActor
    func testFirstSwipes1() throws { firstSwipes(1) }
    @MainActor
    func testFirstSwipes2() throws { firstSwipes(2) }
    @MainActor
    func testFirstSwipes3() throws { firstSwipes(3) }
    @MainActor
    func testFirstSwipes4() throws { firstSwipes(4) }
    @MainActor
    func testFirstSwipes5() throws { firstSwipes(5) }
    @MainActor
    func testFirstSwipes6() throws { firstSwipes(6) }
}
