import MudletCore
import SwiftUI
import Testing

@testable import Mudlet

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    @Test(arguments: ["about", "report"])
    func aScreensTitleIsWholeAtTheLargestTextOnASmallPhone(_ name: String) async throws {
        let title = String(localized: name == "about" ? .aboutTitle : .reportTitle)
        let make = try #require(UITestScreens.screens[name])
        let screen = make(try ScreenHost.context()).frame(width: 375).environment(\.horizontalSizeClass, .compact)
        _ = try await ScreenHost.show(screen, .largestText, ready: title) { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            // The bar's own title is a label of UIKit's, which cuts what it has no room for
            for label in Self.labels(in: try #require(windows.first)) where label.text == title && label.alpha > 0 {
                #expect(label.intrinsicContentSize.width <= label.bounds.width + 1, "\(title) in \(label.frame)")
            }
        }
    }

    // As high as a row of the same words with no icon for the list to wrap them round
    @Test func aSettingsPagesRowHasNoIconToWrapRoundAtTheLargestText() async throws {
        func height(_ view: some View) async throws -> CGFloat {
            let (elements, _) = try await ScreenHost.show(
                view.frame(width: 375).environment(\.horizontalSizeClass, .compact), .largestText, ready: "Display")
            return try #require(elements.first { $0.label.hasPrefix("Display") }).frame.height
        }
        let context = try ScreenHost.context()
        let settings = SettingsView(
            settings: context.engine.settings, games: [context.game.settings], close: {}
        )
        .environment(context.engine)
        let words = NavigationStack {
            List {
                NavigationLink(value: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(SettingsText.title(.display))
                        Text(SettingsText.summary(.display)).font(.subheadline)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        let (row, plain) = (try await height(settings), try await height(words))
        #expect(abs(row - plain) < 4, "\(row) high, and \(plain) with no icon")
    }

    private static func labels(in view: UIView) -> [UILabel] {
        if view.isHidden || view.alpha < 0.01 { return [] }
        return ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap { labels(in: $0) }
    }
}
