import XCTest

final class SwipeProbeUITests: UITestCase {
    private let trace = URL(fileURLWithPath: "/tmp/swipe-trace.log")

    @MainActor
    private func loop(_ name: String, stall: Double = 0, way: String = "none", velocity: XCUIGestureVelocity = .default, times: Int) {
        let games = ["3Kingdoms", "Abandoned Realms", "Achaea"]
        var app = launch(["-swipeStall", "\(stall)", "-swipeWay", way])
        var hid = 0, opened = 0, nothing = 0
        for i in 0..<times {
            let label = games[i % games.count]
            let row = app.collectionViews.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
            guard row.waitForExistence(timeout: 20) else { print("FOUND \(name) \(i): no row"); continue }
            try? Data().write(to: trace)
            row.swipeLeft(velocity: velocity)
            Thread.sleep(forTimeInterval: 1.5)
            let hide = app.buttons["Hide"].firstMatch.exists
            let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', game 1 of 1'")).firstMatch.exists
            if hide { hid += 1 } else if open { opened += 1 } else { nothing += 1 }
            let lines = ((try? String(contentsOf: trace, encoding: .utf8)) ?? "").split(separator: "\n").map {
                String($0.split(separator: " ").last ?? "")
            }
            print("FOUND \(name) \(i): \(hide ? "hide" : open ? "OPENED" : "nothing") \(lines.joined(separator: " "))")
            if hide {
                row.swipeRight()
                Thread.sleep(forTimeInterval: 1)
            }
            if open || app.buttons["Hide"].firstMatch.exists { app = launch(["-swipeStall", "\(stall)", "-swipeWay", way]) }
        }
        print("FOUND \(name) in all: \(hid) hide, \(opened) opened, \(nothing) nothing")
    }

    @MainActor
    func testBusyBefore() throws { loop("busy before", way: "before", times: 12) }

    @MainActor
    func testMovesDropped() throws { loop("no moves", way: "drop", times: 6) }

    @MainActor
    func testEarlyMovesDropped() throws { loop("the last moves alone", way: "dropEarly", times: 12) }
}
