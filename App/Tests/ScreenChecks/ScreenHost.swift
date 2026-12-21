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

    /// Shows `view` in a new window, waits for its elements, and returns them with the window's bounds; the window is
    /// put away after
    static func show(_ view: some View, _ variant: Variant) async throws -> ([ScreenAudit.Element], CGRect) {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let rightToLeft = variant == .rightToLeft
        let root = UIHostingController(
            rootView: view.environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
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
        // SwiftUI lays out over several turns of the run loop, and a navigation bar's items come after the content
        var elements: [ScreenAudit.Element] = []
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            window.layoutIfNeeded()
            let now = ScreenAudit.elements(in: window)
            if !now.isEmpty, now.count == elements.count { break }
            elements = now
        }
        return (elements, window.bounds)
    }

    /// The fake engine's context `UITestScreens` makes its screens from
    static func context() throws -> UITestScreens.Context {
        try #require(try UITestScreens.context(), "the fake game did not open")
    }

    /// The registered screen `name`, checked in each variant: the findings, each named with its variant
    static func check(_ name: String) async throws -> [String] {
        let make = try #require(UITestScreens.screens[name], "no UI test screen named \(name)")
        var findings: [String] = []
        for variant in Variant.allCases {
            let (elements, bounds) = try await show(make(try context()), variant)
            #expect(!elements.isEmpty, "\(name), \(variant): no accessibility elements")
            findings += ScreenAudit.findings(elements, inside: bounds).map { "\(variant): \($0)" }
        }
        return findings
    }
}
