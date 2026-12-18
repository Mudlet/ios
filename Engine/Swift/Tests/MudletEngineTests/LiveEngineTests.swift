import Foundation
import XCTest

/// LiveEngineSmoke on the iOS simulator, against the fake game CI starts on this machine; xcodebuild passes its port
/// as TEST_RUNNER_MUDLET_FAKE_GAME_PORT. Skipped without one.
final class LiveEngineTests: XCTestCase {
    @MainActor
    func testLiveEngineAgainstTheFakeGame() throws {
        guard let port = ProcessInfo.processInfo.environment["MUDLET_FAKE_GAME_PORT"].flatMap(Int.init) else {
            throw XCTSkip("no fake game: set TEST_RUNNER_MUDLET_FAKE_GAME_PORT for xcodebuild test")
        }
        let configDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        var report: [String] = []
        let failures = runLiveEngineSmoke(host: "127.0.0.1", port: port, configDir: configDir) { line in
            print(line)
            report.append(line)
        }
        XCTAssertEqual(failures, 0, report.filter { $0.hasPrefix("FAILED") }.joined(separator: "\n"))
    }
}
