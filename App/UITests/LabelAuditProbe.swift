import MudletCoreTesting
import XCTest

/// Never to merge: what the audit names of a script's labels, with their text's identifier and without
final class LabelAuditProbe: UITestCase {
    @MainActor
    private func tally(_ app: XCUIApplication, _ way: String, _ place: String) throws {
        for turn in 1...3 {
            var found: [String] = []
            try app.performAccessibilityAudit(for: .dynamicType) { issue in
                if let element = issue.element {
                    let waived = Self.ownSizes.contains(element.identifier)
                    let partial = issue.compactDescription.contains("partially")
                    found.append(
                        "\(element.elementType.rawValue) '\(element.label.prefix(30))' id '\(element.identifier)' "
                            + (partial ? "partially" : waived ? "waived" : "FOUND"))
                }
                return true
            }
            print("LABELS \(place) \(way) \(turn):", found.isEmpty ? "nothing" : found.joined(separator: "; "))
        }
    }

    @MainActor
    func testTheDebugScreen() throws {
        for round in 1...4 {
            for way in ["without", "with"] {
                let app = launch(["-uiTestScreen", "scriptLabels"] + (way == "without" ? ["-noLabelTextID"] : []))
                let labels = app.descendants(matching: .any).matching(identifier: "scriptLabel")
                XCTAssertTrue(labels.firstMatch.waitForExistence(timeout: 30))
                print(
                    "ELEMENTS debug \(way) \(round):",
                    labels.allElementsBoundByIndex.map { "\($0.elementType.rawValue) \($0.label)" })
                try tally(app, way, "debug")
                app.terminate()
            }
        }
        XCTFail("a probe, failed to keep its log")
    }

    @MainActor
    func testTheStartersButtons() throws {
        let server = try FakeGameServer()
        defer { server.stop() }
        for round in 1...3 {
            for way in ["without", "with"] {
                let app = launch(way == "without" ? ["-noLabelTextID"] : [], realEngine: true)
                addAGame(app)
                let name = app.textFields["Name"]
                XCTAssertTrue(name.waitForExistence(timeout: 10))
                enter("Fake game", in: name)
                let port = app.textFields["Port"]
                port.tap()
                port.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
                let shown = port.value as? String ?? ""
                port.typeText(
                    String(repeating: XCUIKeyboardKey.delete.rawValue, count: shown.count) + String(server.port))
                enter("127.0.0.1", in: app.textFields["Address"])
                app.buttons["Save"].tap()
                let row = profileRow(app, "Fake game")
                XCTAssertTrue(row.waitForExistence(timeout: 30))
                row.tap()
                let labels = app.descendants(matching: .any).matching(identifier: "scriptLabel")
                XCTAssertTrue(labels.firstMatch.waitForExistence(timeout: 60))
                print(
                    "ELEMENTS starter \(way) \(round):",
                    labels.allElementsBoundByIndex.map { "\($0.elementType.rawValue) \($0.label)" })
                try tally(app, way, "starter")
                app.terminate()
            }
        }
        XCTFail("a probe, failed to keep its log")
    }
}
