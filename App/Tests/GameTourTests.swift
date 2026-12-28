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
        .environment(\.tourSpotlightForTests, true)
        .environment(context.engine)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            column = .detail
        }
    }
}

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    @Test(arguments: [ScreenHost.Variant.plain, .rightToLeft], [false, true])
    func theTourLightsTheTitleBarsButtonsOnceTheScreenIsPushed(_ variant: ScreenHost.Variant, asOnMain: Bool) async throws {
        probeAsOnMain = asOnMain
        defer { probeAsOnMain = false }
        let suite = "GameTourTests.\(variant)"
        let tour = try #require(UserDefaults(suiteName: suite))
        tour.removePersistentDomain(forName: suite)
        defer { tour.removePersistentDomain(forName: suite) }
        let context = try ScreenHost.context()
        // The tour hides the screen under it from accessibility, so the buttons are found without it
        let (elements, _) = try await ScreenHost.show(
            PushedGame(context: context, tour: tour, held: true), variant, ready: "Scripts of")
        let buttons = try ["Scripts of Fake", "Game"].map { label in
            try #require(elements.first { $0.label == label }, "no button \(label)").frame
        }
        let game = PushedGame(context: context, tour: tour, held: false)
        _ = try await ScreenHost.show(game, variant, ready: "Welcome") { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            for _ in 0..<2 { try await Self.nextStep(in: window) }
            for button in buttons {
                try await Self.nextStep(in: window)
                let ring = try #require(
                    ScreenAudit.first(in: window) {
                        Self.identifier(of: $0) == "tourSpotlight"
                    }, "nothing is lit: \(Self.tree(window, 0))"
                ).accessibilityFrame
                print("TOUR main \(asOnMain) \(variant) ring \(ring) button \(button)")
                #expect(
                    abs(ring.midX - button.midX) < 6 && abs(ring.midY - button.midY) < 6,
                    "\(ring) is lit, and the button is at \(button)")
            }
        }
    }

    private static func identifier(of object: NSObject) -> String? {
        let identifier = #selector(getter: UIAccessibilityIdentification.accessibilityIdentifier)
        return object.responds(to: identifier) ? object.perform(identifier)?.takeUnretainedValue() as? String : nil
    }

    private static func tree(_ object: NSObject, _ depth: Int) -> String {
        guard depth < 40 else { return "" }
        let children = ScreenAudit.children(of: object).map { tree($0, depth + 1) }.joined()
        let own = [identifier(of: object), object.isAccessibilityElement ? object.accessibilityLabel ?? "?" : nil]
        let said = own.compactMap { $0 }
        return (said.isEmpty ? "" : "\n\(depth) \(type(of: object)) \(said) \(object.accessibilityFrame)") + children
    }

    private static func nextStep(in window: UIWindow) async throws {
        let next = try #require(
            ScreenAudit.first(in: window) { $0.isAccessibilityElement && $0.accessibilityLabel == "Next" }, "no Next")
        #expect(next.accessibilityActivate())
        try await Task.sleep(for: .milliseconds(700))
    }
}
