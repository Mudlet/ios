import Foundation
import SwiftUI
import Testing

@testable import Mudlet

// The tour is due once, again after Take a UI tour, and on each UI test's run; its steps are desktop's, in its order
@MainActor struct GameTourTests {
    private let defaults: UserDefaults

    init() throws {
        let name = "GameTourTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func dueOnceAndAgainAfterTakeAUITour() {
        let shown = GameTourShown(defaults: defaults)
        #expect(shown.due)
        shown.started()
        #expect(!shown.due)
        #expect(defaults.bool(forKey: "gameTourShown"))
        shown.takeAgain()
        #expect(shown.due)
    }

    @Test func theStepsAreDesktopsInItsOrder() {
        #expect(TourStep.allCases.map(\.target) == [nil, .console, .inputLine, .scripts, .settings, nil])
    }
}

/// The game's screen pushed over the list of games, with the tour over it, as a phone's `RootView` shows them
private struct PushedGame: View {
    let context: UITestScreens.Context
    let tour: UserDefaults
    let held: Bool
    @State private var column = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            Text(verbatim: "Games")
        } detail: {
            NavigationStack {
                GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            }
            .gameTour(held: held, shown: GameTourShown(defaults: tour))
        }
        .environment(context.engine)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            column = .detail
        }
    }
}

/// The tour over stand-ins for the game's text and input line, on the smallest iPhone's screen
private struct TourOnASmallPhone: View {
    nonisolated static let upright = CGSize(width: 375, height: 647)
    // Its height, and no wider than any phone held upright, where the test runs
    nonisolated static let onItsSide = CGSize(width: 375, height: 375)
    // What the title leaves of it
    nonisolated static let underItsTitle = CGSize(width: 667, height: 295)
    let tour: UserDefaults
    let size: CGSize

    var body: some View {
        VStack(spacing: 0) {
            Color.black.tourTarget(.console)
            Text(verbatim: "look").frame(maxWidth: .infinity, minHeight: 60).tourTarget(.inputLine)
        }
        .tourScreen(ready: true)
        .gameTour(held: false, shown: GameTourShown(defaults: tour))
        .frame(width: size.width, height: size.height)
    }
}

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    @Test(arguments: [ScreenHost.Variant.plain, .rightToLeft])
    func theTourLightsTheTitleBarsButtonsOnceTheScreenIsPushed(_ variant: ScreenHost.Variant) async throws {
        let suite = "GameTourTests.\(variant)"
        let tour = try #require(UserDefaults(suiteName: suite))
        tour.removePersistentDomain(forName: suite)
        defer { tour.removePersistentDomain(forName: suite) }
        let context = try ScreenHost.context()
        // The tour hides the screen under it from accessibility, so the buttons are found without it
        let (elements, _) = try await ScreenHost.show(
            PushedGame(context: context, tour: tour, held: true), variant, ready: "Scripts of")
        // Where the ring's top edge is around each button, 6 points above it: over the bar's glass, which iOS lights and
        // dims of itself
        let edges = try ["Scripts of Fake", "Game"].map { label in
            let button = try #require(elements.first { $0.label == label }, "no button \(label)").frame
            return CGRect(x: button.midX - 5, y: button.minY - 7, width: 10, height: 2)
        }
        let game = PushedGame(context: context, tour: tour, held: false)
        _ = try await ScreenHost.show(game, variant, ready: "Welcome") { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            window.overrideUserInterfaceStyle = .light
            for _ in 0..<2 { try await Self.nextStep(in: window) }
            // As drawn, as the ring is no element here
            for (lit, dimmed) in [(0, 1), (1, 0)] {
                try await Self.nextStep(in: window)
                let bright = try edges.map { try Self.brightness(of: window, in: $0) }
                #expect(bright[lit] > bright[dimmed] + 0.2, "at \(edges) it is this bright: \(bright)")
            }
        }
    }

    // At the largest text a step's words are taller than the screen: they scroll, and the buttons do not
    @Test(arguments: [TourOnASmallPhone.upright, TourOnASmallPhone.onItsSide])
    func theTourAtTheLargestTextKeepsItsButtonsInSightAndStartsEachStepAtItsTop(_ size: CGSize) async throws {
        try await showTourOnASmallPhone(.largestText, size) { window in
            for step in TourStep.allCases {
                let card = try #require(Self.tourCard(in: window), "\(step)")
                let title = try #require(Self.element(String(localized: step.title), in: window), "\(step)")
                #expect(title.minY >= card.minY, "\(step): the title at \(title) in the card at \(card)")
                let next = step == .done ? "Finish" : "Next"
                let button = try #require(Self.element(next, in: window), "\(step)")
                #expect(card.contains(button), "\(step): \(next) at \(button) in the card at \(card)")
                #expect(card.height <= size.height, "\(step): the card at \(card)")
                if step != .done {
                    let skip = try #require(Self.element("Skip tour", in: window), "\(step)")
                    #expect(card.contains(skip), "\(step): Skip tour at \(skip) in the card at \(card)")
                }
                for scroll in Self.scrollViews(in: window) {
                    let foot = scroll.contentSize.height - scroll.bounds.height
                    if foot > 0 { scroll.setContentOffset(CGPoint(x: 0, y: foot), animated: false) }
                }
                try await Task.sleep(for: .milliseconds(300))
                if step != .done { try await Self.nextStep(in: window) }
            }
        }
    }

    @Test func theToursWordsAreWholeWithThePhoneOnItsSide() async throws {
        try await showTourOnASmallPhone(.plain, TourOnASmallPhone.underItsTitle) { window in
            for step in TourStep.allCases {
                for scroll in Self.scrollViews(in: window) {
                    #expect(
                        scroll.contentSize.height <= scroll.bounds.height + 1,
                        "\(step): \(scroll.bounds.height) of its words' \(scroll.contentSize.height)")
                }
                if step != .done { try await Self.nextStep(in: window) }
            }
        }
    }

    // Black on the dimmed screen's black, and white words on the dark appearance's light sandstone, are hard to see
    @Test func theTourInDarkHasACardThatStandsOutAndDarkWordsOnItsButton() async throws {
        try await showTourOnASmallPhone(.plain) { window in
            window.overrideUserInterfaceStyle = .dark
            try await Task.sleep(for: .milliseconds(500))
            let card = try #require(Self.tourCard(in: window))
            let edge = CGRect(x: card.midX - 5, y: card.minY - 1, width: 10, height: 3)
            let outside = CGRect(x: card.midX - 5, y: card.minY - 40, width: 10, height: 4)
            let bright = try [edge, outside].map { try Self.brightness(of: window, in: $0) }
            #expect(bright[0] > bright[1] + 0.1, "the card's edge and the screen around it are this bright: \(bright)")
            let button = try #require(Self.element("Next", in: window))
            // Within the button's round ends, where the card shows
            let words = button.insetBy(dx: 14, dy: 8)
            let darkest = try stride(from: words.minX, to: words.maxX - 1, by: 1).map {
                try Self.brightness(of: window, in: CGRect(x: $0, y: words.minY, width: 1, height: words.height))
            }.min()
            let fill = try Self.brightness(
                of: window, in: CGRect(x: words.minX, y: button.minY + 2, width: words.width, height: 2))
            #expect(try #require(darkest) < fill - 0.2, "words \(darkest ?? 0) on \(fill)")
        }
    }

    private func showTourOnASmallPhone(
        _ variant: ScreenHost.Variant, _ size: CGSize = TourOnASmallPhone.upright,
        whileShown: (UIWindow) async throws -> Void
    ) async throws {
        let suite = "GameTourTests.small.\(variant)"
        let tour = try #require(UserDefaults(suiteName: suite))
        tour.removePersistentDomain(forName: suite)
        defer { tour.removePersistentDomain(forName: suite) }
        _ = try await ScreenHost.show(TourOnASmallPhone(tour: tour, size: size), variant, ready: "Welcome") { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            try await whileShown(try #require(windows.first))
        }
    }

    /// Where the tour's card is
    private static func tourCard(in window: UIWindow) -> CGRect? {
        let name = String(localized: .tourName)
        return ScreenAudit.first(in: window) { $0.accessibilityLabel == name }?.accessibilityFrame
    }

    private static func element(_ label: String, in window: UIWindow) -> CGRect? {
        ScreenAudit.elements(in: window).first { $0.label == label }?.frame
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap { scrollViews(in: $0) }
    }

    /// How bright what the window shows in area is on average, from 0, black, to 1
    static func brightness(of window: UIWindow, in area: CGRect) throws -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        var pixel: [UInt8] = [0]
        let drawn = pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            // One pixel of the whole, which is its average
            context?.interpolationQuality = .high
            if let picture = image.cgImage { context?.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
            return context != nil && image.cgImage != nil
        }
        try #require(drawn, "the window was not drawn")
        return Double(pixel[0]) / 255
    }

    private static func nextStep(in window: UIWindow) async throws {
        let next = try #require(
            ScreenAudit.first(in: window) { $0.isAccessibilityElement && $0.accessibilityLabel == "Next" }, "no Next")
        #expect(next.accessibilityActivate())
        try await Task.sleep(for: .milliseconds(700))
    }
}
