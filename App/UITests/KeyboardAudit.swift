import XCTest

extension UITestCase {
    // UITestCase's audit, less two more findings: the keyboard is up in these tests, and its own predictions bar has
    // an empty cell the audit finds; and a search field's clear button, which UIKit draws at 20 points on an iPad and
    // the app cannot size. Text under or just below a navigation bar is left alone too, as UITestCase's audit leaves
    // it: the audit measures it against the blur of the bar's edge; and as it does, the game's lines' size as a target,
    // inline text WCAG exempts, text whose Dynamic Type the audit finds only partly unsupported, a field's text,
    // which scrolls in its one line, and the contrast and size of text whose colours and size are not the app's
    // (`ownColours`, `ownSizes`)
    @MainActor
    func auditOverKeyboard(_ app: XCUIApplication) throws {
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        let keyboard = app.keyboards.firstMatch
        let keyboardFrame = keyboard.exists ? keyboard.frame.insetBy(dx: 0, dy: -60) : .null
        let searchFields = app.searchFields.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAuditByType { issue in
            let element = issue.element
            let ignored =
                element == nil
                || (issue.auditType == .textClipped
                    && element.map { [.button, .textField, .secureTextField].contains($0.elementType) } == true)
                || (issue.auditType == .contrast
                    && element.map { found in
                        !found.isEnabled || bars.contains { $0.insetBy(dx: 0, dy: -60).intersects(found.frame) }
                            || UITestCase.ownColours.contains(found.identifier)
                    } == true)
                || (issue.auditType == .dynamicType
                    && (element.map { found in
                        bars.contains { $0.contains(found.frame) } || UITestCase.ownSizes.contains(found.identifier)
                    } == true
                        || issue.compactDescription.contains("partially")))
                || (issue.auditType == .sufficientElementDescription
                    && element.map { keyboardFrame.contains($0.frame) } == true)
                || (issue.auditType == .hitRegion
                    && element.map { UITestCase.gameText.contains($0.identifier) } == true)
                || (issue.auditType == .hitRegion && element?.elementType == .button
                    && element.map { button in searchFields.contains { $0.contains(button.frame) } } == true)
            print(
                "audit: \(ignored ? "ignored" : "FOUND") \(issue.compactDescription) on",
                element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element")
            return ignored
        }
    }
}
