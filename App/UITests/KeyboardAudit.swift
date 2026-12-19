import XCTest

extension UITestCase {
    // UITestCase's audit, less one more finding: the keyboard is up in these tests, and its own predictions bar has
    // an empty cell the audit finds
    @MainActor
    func auditOverKeyboard(_ app: XCUIApplication) throws {
        let bar = app.navigationBars.firstMatch
        let barFrame = bar.exists ? bar.frame : .null
        let keyboard = app.keyboards.firstMatch
        let keyboardFrame = keyboard.exists ? keyboard.frame.insetBy(dx: 0, dy: -60) : .null
        try app.performAccessibilityAudit { issue in
            let element = issue.element
            let ignored =
                (issue.auditType == .textClipped && element?.elementType == .button)
                || (issue.auditType == .contrast && element?.isEnabled == false)
                || (issue.auditType == .dynamicType && element.map { barFrame.contains($0.frame) } == true)
                || (issue.auditType == .sufficientElementDescription
                    && element.map { keyboardFrame.contains($0.frame) } == true)
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
