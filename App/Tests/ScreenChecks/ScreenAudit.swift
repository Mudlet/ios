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
        /// What VoiceOver's rotor has for it beside a double tap, each by its name
        var actions: [UIAccessibilityCustomAction] = []
        /// Text typed into it, which no trait says
        var textEntry = false
        /// Where the text is typed, for one of UIKit's fields: in a row with its name beside it, VoiceOver's frame is the
        /// whole row's
        var field: CGRect?
        /// How far each list it is in can still scroll, the outermost first
        var travels: [Travel] = []
        /// Where the bars it scrolls sideways in show it: the rest of it is not drawn
        var shown = CGRect.infinite

        /// What is drawn of it, nothing where it is scrolled out of its bar, which VoiceOver scrolls it back into
        var drawn: CGRect { frame.intersection(shown) }

        /// Something a finger or VoiceOver acts on
        var interactive: Bool {
            textEntry || !traits.intersection([.button, .link, .adjustable, .searchField, .keyboardKey]).isEmpty
        }

        var description: String { "'\(label)' \(frame)" }
    }

    /// How far a view that scrolls up and down can still move its content, and where it shows it
    struct Travel: Equatable {
        let up: CGFloat
        let down: CGFloat
        let shown: CGRect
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
        collect(view, travels: [], shown: .infinite, into: &found)
        return found
    }

    private static func collect(
        _ object: NSObject, travels above: [Travel], shown around: CGRect, into found: inout [Element]
    ) {
        // A text view scrolls its text, not itself
        let scrolls = object is UITextView ? nil : object as? UIScrollView
        let travels = above + (scrolls.flatMap(travel).map { [$0] } ?? [])
        var shown = around
        if let scrolls, scrolls.clipsToBounds, scrolls.contentSize.width > scrolls.bounds.width + 1 {
            shown = shown.intersection(scrolls.convert(scrolls.bounds, to: nil))
        }
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
        if object.accessibilityElementsHidden { return }
        if object.isAccessibilityElement {
            found.append(
                Element(
                    label: object.accessibilityLabel ?? "", value: object.accessibilityValue ?? "",
                    traits: object.accessibilityTraits, frame: object.accessibilityFrame,
                    actions: object.accessibilityCustomActions ?? [],
                    textEntry: object is UITextField || object is UITextView,
                    field: (object as? UITextField).map { $0.convert($0.bounds, to: nil) }, travels: travels,
                    shown: shown))
            return
        }
        var children = Self.children(of: object)
        // VoiceOver reads a modal view alone, and none of its siblings
        if let modal = children.last(where: \.accessibilityViewIsModal) {
            children = [modal]
        }
        for child in children { collect(child, travels: travels, shown: shown, into: &found) }
    }

    private static func children(of object: NSObject) -> [NSObject] {
        if let elements = object.accessibilityElements as? [NSObject] { return elements }
        if case let count = object.accessibilityElementCount(), count > 0, count != NSNotFound {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        }
        return (object as? UIView)?.subviews ?? []
    }

    /// The first object under `object` that `wanted` takes, to act on; one beside a modal view too, as XCUITest reads
    static func first(in object: NSObject, where wanted: (NSObject) -> Bool) -> NSObject? {
        if wanted(object) { return object }
        for child in children(of: object) {
            if let found = first(in: child, where: wanted) { return found }
        }
        return nil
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
                // Two of one bar move together, so those scrolled out of it are over each other once it scrolls back
                let shared =
                    first.shown == second.shown
                    ? first.frame.intersection(second.frame) : first.drawn.intersection(second.drawn)
                // Overlapping by more than a sliver, and neither the other's container, as a row holding its button;
                // one exactly over the other, which hides it, is found too
                let nested =
                    !same(first.frame, second.frame)
                    && (first.frame.contains(second.frame) || second.frame.contains(first.frame))
                if !shared.isNull, shared.width > 1, shared.height > 1, !nested, !scrollsClear(first, second) {
                    findings.append(Finding(check: .overlappingControls, element: "\(first) and \(second)"))
                }
            }
        }
        return findings
    }

    /// Nil for a view that does not scroll up and down, as a bar that scrolls sideways, which stays where it is
    private static func travel(_ view: UIScrollView) -> Travel? {
        let insets = view.adjustedContentInset
        let up = view.contentSize.height + insets.bottom - view.bounds.height - view.contentOffset.y
        let down = view.contentOffset.y + insets.top
        guard up > 1 || down > 1 else { return nil }
        return Travel(up: up, down: down, shown: view.convert(view.bounds.inset(by: insets), to: nil))
    }

    /// Whether one is a row that scrolls out from under the other, as from under the search field iOS 26 floats over a
    /// list's foot, or a bar pinned there: its list has that far to go, and a finger's height of it shows then. A list
    /// both are in moves the two together
    private static func scrollsClear(_ first: Element, _ second: Element) -> Bool {
        [(first, second), (second, first)].contains { row, bar in
            row.travels.contains { travel in
                guard !bar.travels.contains(travel) else { return false }
                let above = row.frame.maxY - bar.frame.minY <= travel.up + 1
                let below = bar.frame.maxY - row.frame.minY <= travel.down + 1
                return (above && bar.frame.minY - travel.shown.minY >= leastTarget)
                    || (below && travel.shown.maxY - bar.frame.maxY >= leastTarget)
            }
        }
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
