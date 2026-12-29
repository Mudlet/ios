import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    @Test func theMapInFrontKeepsHalfOfASmallPhonesScreenAtTheLargestText() async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        // What the title and the input line leave of the smallest iPhone
        let size = CGSize(width: 375, height: 462)
        let screen = MapScreen(model: context.game.mapModel)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .regular)
            .frame(width: size.width, height: size.height)
        let (elements, _) = try await ScreenHost.show(screen, .largestText, ready: "Area: ")
        let info = try #require(elements.first { $0.label.hasPrefix("Map info") }, "no info among \(elements)").frame
        let area = try #require(elements.first { $0.label.hasPrefix("Area: ") }, "no area among \(elements)").frame
        // To the edge of the area's bar, 6 points round it
        let map = area.minY - 6 - info.maxY
        #expect(map >= size.height / 2, "\(map) of \(size.height) between \(info) and \(area)")
    }

    @Test(.takesKeyboardTurn) func theAreasBarIsNotOverTheMapsInfoWithTheKeyboardUp() async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        // The keyboard takes 258 points of the 462 the map in front has on the smallest iPhone
        let screen = MapScreen(model: context.game.mapModel)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .regular)
            .frame(width: 375, height: 204)
        // What is told of the keyboard is asked for first, as it listens from then
        #expect(!PadConditions.shared.keyboardUp)
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
        let (elements, _) = try await ScreenHost.show(screen, .largestText, ready: "Map info")
        let info = try #require(elements.first { $0.label.hasPrefix("Map info") }, "no info among \(elements)").frame
        if let area = elements.first(where: { $0.label.hasPrefix("Area: ") })?.frame {
            #expect(!info.intersects(area.insetBy(dx: -6, dy: -6)), "\(area) over \(info)")
        }
    }

    @Test func theSmallMapsButtonKeepsItsSymbolInItsCircleAtTheLargestText() async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        let screen = GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            .environment(context.engine)
        _ = try await ScreenHost.show(screen, .largestText, ready: "Show the map's controls") { elements in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            window.overrideUserInterfaceStyle = .dark
            try await Task.sleep(for: .milliseconds(500))
            let button = try #require(elements.first { $0.label == "Show the map's controls" }).frame
            // Left of the circle, 32 points of the button's 44, a slice at a time: white is the symbol's alone
            let brightest = try stride(from: 8.0, to: 36, by: 2).map {
                try Self.brightness(
                    of: window, in: CGRect(x: button.minX + 1, y: button.minY + $0, width: 3, height: 2))
            }.max()
            #expect(try #require(brightest) < 0.6, "the symbol goes over the edge of its circle in \(button)")
        }
    }
}
