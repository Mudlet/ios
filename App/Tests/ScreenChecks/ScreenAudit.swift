import SwiftUI
import UIKit

/// A screen's accessibility elements as VoiceOver reaches them, read in the app's process, and the checks run on them
/// in seconds where XCUITest's audit takes minutes a screen (`CONTRIBUTING.md`, "Test"). What only the system's
/// audit sees, clipped text and contrast, stays with the UI tests.
@MainActor
enum ScreenAudit {
    /// One element: what VoiceOver says, its traits and where it is, in the window's points
    struct Element: CustomStringConvertible {
        let label: String
        let value: String
        let traits: UIAccessibilityTraits
        let frame: CGRect
        /// Text typed into it, which no trait says
        var textEntry = false
        /// Where the list it scrolls in shows it clear of the bars over the list, nil outside one: by the list's own
        /// insets, which a bar pinned over it adds to
        var clear: CGRect?

        /// Something a finger or VoiceOver acts on
        var interactive: Bool {
            textEntry || !traits.intersection([.button, .link, .adjustable, .searchField, .keyboardKey]).isEmpty
        }

        var description: String { "'\(label)' \(frame)" }
    }

    /// What a check found, naming the element
    struct Finding: CustomStringConvertible, Equatable {
        let check: Check
        let element: String

        var description: String { "\(check.rawValue): \(element)" }
    }

    enum Check: String, CaseIterable {
        case unlabelled = "an element VoiceOver has no words for"
        case smallTarget = "a control smaller than 24 points across"
        case noHeading = "no heading on the screen"
        case overlappingControls = "two controls over each other"
    }

    /// The least side of a control, WCAG 2.2's 2.5.8 (AA): 24 points
    static let leastTarget: CGFloat = 24

    /// The elements under `view`, in VoiceOver's order: an element's own, or its container's, or its subviews'
    static func elements(in view: UIView) -> [Element] {
        var found: [Element] = []
        collect(view, clear: nil, into: &found)
        return found
    }

    private static func collect(_ object: NSObject, clear above: CGRect?, into found: inout [Element]) {
        // A text view scrolls its text, not itself
        let clear = object is UITextView ? above : (object as? UIScrollView).flatMap(clearArea) ?? above
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
        if object.accessibilityElementsHidden { return }
        if object.isAccessibilityElement {
            found.append(
                Element(
                    label: object.accessibilityLabel ?? "", value: object.accessibilityValue ?? "",
                    traits: object.accessibilityTraits, frame: object.accessibilityFrame,
                    textEntry: object is UITextField || object is UITextView, clear: clear))
            return
        }
        var children: [NSObject] = []
        if let elements = object.accessibilityElements as? [NSObject] {
            children = elements
        } else if case let count = object.accessibilityElementCount(), count > 0, count != NSNotFound {
            children = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        } else if let view = object as? UIView {
            children = view.subviews
        }
        // VoiceOver reads a modal view alone, and none of its siblings
        if let modal = children.last(where: \.accessibilityViewIsModal) {
            children = [modal]
        }
        for child in children { collect(child, clear: clear, into: &found) }
    }

    /// Each check's findings among the elements; `inside` is the window's bounds, outside which nothing is checked, as a
    /// list's rows past its foot are not on the screen
    static func findings(_ elements: [Element], inside window: CGRect) -> [Finding] {
        let shown = elements.filter { window.intersects($0.frame) && !$0.frame.isEmpty }
        var findings: [Finding] = []
        for element in shown {
            // A text field's value is what is typed in it, or its placeholder until something is: neither is its name
            if element.label.trimmingCharacters(in: .whitespaces).isEmpty
                && (element.textEntry || element.value.trimmingCharacters(in: .whitespaces).isEmpty)
            {
                findings.append(Finding(check: .unlabelled, element: element.description))
            }
            if element.interactive, min(element.frame.width, element.frame.height) < leastTarget,
                !hasRoom(element, among: shown)
            {
                findings.append(Finding(check: .smallTarget, element: element.description))
            }
        }
        if !shown.contains(where: { $0.traits.contains(.header) }) {
            findings.append(Finding(check: .noHeading, element: "the screen"))
        }
        let controls = shown.filter(\.interactive)
        for (index, first) in controls.enumerated() {
            for second in controls[(index + 1)...] {
                let shared = overlap(first, second)
                // Overlapping by more than a sliver, and neither the other's container, as a row holding its button;
                // one exactly over the other, which hides it, is found too
                let nested =
                    !same(first.frame, second.frame)
                    && (first.frame.contains(second.frame) || second.frame.contains(first.frame))
                if !shared.isNull, shared.width > 1, shared.height > 1, !nested {
                    findings.append(Finding(check: .overlappingControls, element: "\(first) and \(second)"))
                }
            }
        }
        return findings
    }

    /// Where a view that scrolls up and down shows its content clear of what is over its edges, in the window; nil for
    /// one that does not, as a bar that scrolls sideways, which stays where it is
    private static func clearArea(_ view: UIScrollView) -> CGRect? {
        let insets = view.adjustedContentInset
        guard view.contentSize.height + insets.top + insets.bottom > view.bounds.height + 1 else { return nil }
        return view.convert(view.bounds.inset(by: insets), to: nil)
    }

    /// Where two controls lie over each other for good. A row under a bar, or under the search field iOS 26 floats over
    /// a list, is not covered where the list's insets let it scroll clear: only what covers it within the clear area
    private static func overlap(_ first: Element, _ second: Element) -> CGRect {
        let shared = first.frame.intersection(second.frame)
        guard first.clear != second.clear else { return shared }
        return [first.clear, second.clear].compactMap { $0 }.reduce(shared) { $0.intersection($1) }
    }

    /// The least height of a line of text, below which a field is squashed
    static let leastLine: CGFloat = 18

    /// Whether a text field a line high is a target large enough, by 2.5.8's exception for one with room around it: a
    /// circle as wide as the least target, on its middle, meets no other control, nor another small one's circle. For a
    /// field in its row of a form, whose height alone is short: a button that small is still found
    private static func hasRoom(_ element: Element, among elements: [Element]) -> Bool {
        guard element.textEntry, element.frame.width >= leastTarget, element.frame.height >= leastLine else {
            return false
        }
        let middle = CGPoint(x: element.frame.midX, y: element.frame.midY)
        return !elements.contains { other in
            guard other.interactive, !same(other.frame, element.frame) else { return false }
            if min(other.frame.width, other.frame.height) < leastTarget,
                hypot(other.frame.midX - middle.x, other.frame.midY - middle.y) < leastTarget
            {
                return true
            }
            let x = max(other.frame.minX - middle.x, 0, middle.x - other.frame.maxX)
            let y = max(other.frame.minY - middle.y, 0, middle.y - other.frame.maxY)
            return hypot(x, y) < leastTarget / 2
        }
    }

    /// The same frame but for rounding, less than a 3x screen's pixel apart, so a row's control a pixel in from it is
    /// still the row's
    private static func same(_ first: CGRect, _ second: CGRect) -> Bool {
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 0.1 }
        return near(first.minX, second.minX) && near(first.minY, second.minY) && near(first.maxX, second.maxX)
            && near(first.maxY, second.maxY)
    }
}
