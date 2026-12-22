import XCTest

// Probe, not for main: what takes Command-?, the same item on other keys as controls
final class KeyProbeUITests: UITestCase {
    private static let path = "/tmp/mudlet-key-probe.log"

    /// k: the item on Command-K; 1: on Command-!, another shifted key; h, g: in the app's or the Game menu; x: the
    /// system's Help menu out before SwiftUI's; y: its Help command out after; s: something answers showHelp:;
    /// r: a key command of the front controller with priority over the system's
    @MainActor
    func testHelpKey() throws {
        for (fix, key) in [
            ("", "?"), ("k", "k"), ("1", "!"), ("g", "?"), ("gk", "k"), ("s", "?"), ("r", "?"), ("y", "?"), ("yg", "?"),
            ("xg", "?"), ("xh", "?"),
        ] {
            print("PROBE ===== fix '\(fix)' Command-\(key)")
            try? FileManager.default.removeItem(atPath: Self.path)
            let app = XCUIApplication()
            app.launchArguments +=
                Self.fakeEngine + Self.noNotificationsExplanation + Self.noGameTour + Self.noCallouts
                + ["-keyProbe", "YES", "-keyFix", fix.isEmpty ? "none" : fix] + Self.reset
            app.launch()
            guard app.buttons["Help and about"].waitForExistence(timeout: 30) else {
                print("PROBE no list")
                continue
            }
            Thread.sleep(forTimeInterval: 2)
            app.pressKey(key, modifierFlags: .command)
            let shown = app.navigationBars["Help and about"].waitForExistence(timeout: 4)
            for line in ((try? String(contentsOfFile: Self.path, encoding: .utf8)) ?? "no log").split(separator: "\n")
            where !line.contains("watching") && !line.contains("unwatched") {
                print("PROBE     \(line)")
            }
            print("PROBE RESULT fix '\(fix)' Command-\(key): \(shown ? "WORKED" : "NOTHING")")
            app.terminate()
        }
    }
}
