import XCTest

/// Throwaway: each `testFault…` is to fail, and the other two to pass
final class SeededFaultUITests: UITestCase {
    @MainActor
    private func open(_ fault: String) -> XCUIApplication {
        let app = launch(["-uiTestScreen", "seededFault", "-auditFault", fault])
        XCTAssertTrue(app.staticTexts["Nothing wrong here"].waitForExistence(timeout: 30))
        screenshot(app, named: "seeded-\(fault)")
        return app
    }

    @MainActor func testNoFault() throws { try audit(open("none")) }
    @MainActor func testFaultContrast() throws { try audit(open("contrast")) }
    @MainActor func testFaultElementDetection() throws { try audit(open("elementDetection")) }
    @MainActor func testFaultHitRegion() throws { try audit(open("hitRegion")) }
    @MainActor func testFaultDescription() throws { try audit(open("description")) }
    @MainActor func testFaultDynamicType() throws { try audit(open("dynamicType")) }
    @MainActor func testFaultTextClipped() throws { try audit(open("textClipped")) }
    @MainActor func testFaultTrait() throws { try audit(open("trait")) }

    /// What each type's own audit names, and what one for the rest of `.all` does
    @MainActor
    func testWhatTheRestNames() throws {
        let app = open("all")
        let rest = XCUIAccessibilityAuditType.all.subtracting(
            XCUIAccessibilityAuditType(XCUIApplication.auditTypes.map(\.type)))
        print("seeded: all is", XCUIAccessibilityAuditType.all.rawValue, "the rest", rest.rawValue)
        for (name, type) in XCUIApplication.auditTypes + [("the rest", rest)] {
            try app.performAccessibilityAudit(for: type) { issue in
                print(
                    "seeded: [\(name)] type \(issue.auditType.rawValue)", issue.compactDescription, "on",
                    issue.element.map { "'\($0.label)'" } ?? "no element")
                return true
            }
        }
    }
}
