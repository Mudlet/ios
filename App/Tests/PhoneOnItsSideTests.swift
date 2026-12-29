import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

/// The game's screen in what its title and the keyboard leave of the smallest iPhone on its side
private struct GameOverAKeyboardOnItsSide: View {
    static let size = CGSize(width: 667, height: 90)
    let context: UITestScreens.Context

    var body: some View {
        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            .environment(context.engine)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .compact)
            .frame(width: Self.size.width, height: Self.size.height)
    }
}

private enum OverTheText: CaseIterable {
    case banner, search, connect

    var labels: [String] {
        switch self {
        case .banner: ["Connection to Fake lost.", "Reconnect to Fake"]
        case .search: ["Find older", "Close the search"]
        case .connect: ["Connect to Fake"]
        }
    }
}

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    // At the usual text size too, where the banner and the input line were more than there is
    @Test(.takesKeyboardTurn, arguments: [ScreenHost.Variant.plain, .largestText], OverTheText.allCases)
    fileprivate func theInputLineIsOverTheKeyboardWithThePhoneOnItsSide(
        _ variant: ScreenHost.Variant, _ above: OverTheText
    ) async throws {
        let context = try ScreenHost.context()
        // The game's end is a drop, the player's own offers Connect
        if above == .connect {
            context.game.disconnect()
        } else {
            try #require(context.game.engine as? FakeEngine).play([.disconnect])
        }
        if above == .search {
            context.game.line("The wind moves the leaves.", runs: [], isPrompt: false, time: 0, lineId: 0)
            context.kept.searching = true
            context.kept.search.queryChanged("wind")
        }
        // What is told of the keyboard is asked for first, as it listens from then
        #expect(!PadConditions.shared.keyboardUp)
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
        let screen = GameOverAKeyboardOnItsSide(context: context)
        _ = try await ScreenHost.show(screen, variant, ready: above.labels[0]) { _ in
            // The search counts its lines half a second after it is asked for
            try await Task.sleep(for: .seconds(1))
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            let elements = ScreenAudit.elements(in: window)
            let safe = window.bounds.inset(by: window.safeAreaInsets)
            let size = GameOverAKeyboardOnItsSide.size
            let room = (safe.midY - size.height / 2 - 1)...(safe.midY + size.height / 2 + 1)
            for label in above.labels + ["Command", "Send"] {
                let frame = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                #expect(room.contains(frame.minY) && room.contains(frame.maxY), "\(label) at \(frame), not in \(room)")
            }
        }
    }
}
