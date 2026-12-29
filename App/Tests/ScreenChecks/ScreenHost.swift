import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// A screen of `UITestScreens`, over its fake engine with one game connected, shown in a window of its own in the
/// app's scene, at the size the simulator's screen has, in each way the UI tests check it but the double-length
/// pseudolanguage, which a launch argument alone gives
@MainActor
enum ScreenHost {
    enum Variant: String, CaseIterable, CustomStringConvertible {
        case plain
        case largestText = "largest text"
        case rightToLeft = "right to left"

        var description: String { rawValue }
    }

    /// libAccessibility's `_AXSSetAutomationEnabled`, which turns accessibility automation on or off: without an
    /// assistive app or XCUITest reading it, SwiftUI makes no accessibility elements at all (run 50810445383 read none).
    /// As AccessibilitySnapshot turns it on for its tests. The unit tests run in the app's process, so it is on only
    /// while a screen is checked, then as it was (`_AXSAutomationEnabled`) for every other test
    private static let automation: (get: @convention(c) () -> UInt8, set: @convention(c) (Int32) -> Void)? = {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
            let get = dlsym(library, "_AXSAutomationEnabled"), let set = dlsym(library, "_AXSSetAutomationEnabled")
        else { return nil }
        return (
            unsafeBitCast(get, to: (@convention(c) () -> UInt8).self),
            unsafeBitCast(set, to: (@convention(c) (Int32) -> Void).self)
        )
    }()

    /// Shows `view` in a new window, waits until an element's label begins with `ready` and nothing has changed for
    /// three reads in a row, and returns its elements with the window's bounds; the window is put away after, once
    /// whileShown has run
    static func show(
        _ view: some View, _ variant: Variant, ready: String = "",
        whileShown: ([ScreenAudit.Element]) async throws -> Void = { _ in }
    ) async throws -> ([ScreenAudit.Element], CGRect) {
        let automation = try #require(Self.automation, "accessibility automation could not be turned on")
        // A Boolean, one byte
        let before: Int32 = automation.get() == 0 ? 0 : 1
        automation.set(1)
        defer { automation.set(before) }
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let rightToLeft = variant == .rightToLeft
        let root = UIHostingController(
            // The phase of a window made here is not the app's scene's, and a screen may close what it shows away from it
            rootView: view.environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
                .environment(\.scenePhase, .active))
        let window = UIWindow(windowScene: scene)
        // On a phone smaller than CI's as high as that: a list makes only the rows in view, which the checks look for
        window.frame = scene.screen.bounds
        window.frame.size.height = max(window.frame.height, 874)
        if variant == .largestText {
            window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        }
        if rightToLeft {
            window.traitOverrides.layoutDirection = .rightToLeft
            root.view.semanticContentAttribute = .forceRightToLeft
        }
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        // SwiftUI lays out over several turns of the run loop, a navigation bar's items come after the content, and a
        // screen's task fills it in later still: up to 30 seconds, as the UI tests wait, as a report's collecting took
        // more than ten on CI
        var elements: [ScreenAudit.Element] = []
        var unchanged = 0
        for _ in 0..<300 {
            try await Task.sleep(for: .milliseconds(100))
            window.layoutIfNeeded()
            let now = ScreenAudit.elements(in: window)
            let same = now.map(\.description) == elements.map(\.description)
            elements = now
            unchanged = same ? unchanged + 1 : 0
            // Not on empty reads, which come before SwiftUI has made its elements
            if unchanged >= 3, elements.contains(where: { $0.label.hasPrefix(ready) }) { break }
        }
        #expect(
            elements.contains { $0.label.hasPrefix(ready) },
            "\(variant): nothing labelled \(ready) within 30 seconds, among \(elements.map(\.label))")
        try await whileShown(elements)
        return (elements, window.bounds)
    }

    /// The fake engine's context `UITestScreens` makes its screens from
    static func context() throws -> UITestScreens.Context {
        try #require(try UITestScreens.context(), "the fake game did not open")
    }

    /// The registered screen `name`, checked in each variant once an element's label begins with `ready`, as
    /// `ScreensUITests` waits for it, or with `readyLargest` at the largest text, where `ready` may be below the screen:
    /// the findings, each named with its variant
    static func check(_ name: String, ready: String, readyLargest: String? = nil) async throws -> [String] {
        let make = try #require(UITestScreens.screens[name], "no UI test screen named \(name)")
        var findings: [String] = []
        for variant in Variant.allCases {
            let label = variant == .largestText ? readyLargest ?? ready : ready
            let (elements, bounds) = try await show(make(try context()), variant, ready: label)
            #expect(!elements.isEmpty, "\(name), \(variant): no accessibility elements")
            findings += ScreenAudit.findings(elements, inside: bounds).map { "\(variant): \($0)" }
        }
        return findings
    }
}
