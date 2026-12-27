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

/// The game's screen pushed over the list of games, as a phone's `RootView` shows it
private struct PushedGame: View {
    let context: UITestScreens.Context
    let targets: TourTargets
    @State private var column = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            Text(verbatim: "Games")
        } detail: {
            NavigationStack {
                GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            }
        }
        .environment(\.tourTargets, targets)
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
    @Test(arguments: [false, true]) func theTourFindsTheTitleBarsButtonsOnceTheScreenIsPushed(asOnMain: Bool) async throws {
        let targets = TourTargets()
        let context = try ScreenHost.context()
        _ = try await ScreenHost.show(PushedGame(context: context, targets: targets), .plain, ready: "Scripts of") {
            for (target, label) in [(TourTarget.scripts, "Scripts of Fake"), (.settings, "Game")] {
                let button = try #require($0.first { $0.label == label }, "no button \(label)").frame
                let found = try #require(asOnMain ? targets.frames[target] : targets.frame(of: target), "\(label) is not found")
                #expect(
                    abs(found.midX - button.midX) < 6 && abs(found.midY - button.midY) < 6,
                    "\(label) is found at \(found), and is at \(button)")
            }
        }
    }
}
