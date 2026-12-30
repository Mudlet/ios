import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

/// The game's screen in what its title and the keyboard leave of the smallest iPhone on its side
private struct GameOverAKeyboardOnItsSide: View {
    static let size = CGSize(width: 667, height: 90)
    let context: UITestScreens.Context
    /// At an address longer than a row holds beside Connect
    private var profile: Profile? {
        var profile = context.engine.profiles.first
        profile?.host = String(repeating: "a-long-name.", count: 8) + "example.com"
        return profile
    }

    var body: some View {
        GameView(game: context.game, profile: profile, kept: context.kept)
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

/// The map in front of an iPhone 17 on its side, over the input line
private struct LowMap: View {
    let context: UITestScreens.Context
    let height: CGFloat

    var body: some View {
        MapScreen(model: context.game.mapModel)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .compact)
            .frame(width: 734, height: height)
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
        // Nothing completes it, which has a note beside the buttons
        context.kept.typed.put("zzz", whole: false)
        // What has rows over and under the input line where there is room
        context.game.replay(Replay(playing: true, paused: false, speed: 1))
        let suggestions = CommandSuggestions.state(for: context.game.name)
        suggestions.pin("look")
        defer { CommandSuggestions.forget(context.game.name) }
        try await until("the command is not pinned") { suggestions.pinned == ["look"] }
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
            let complete = try #require(
                ScreenAudit.first(in: window) {
                    $0.isAccessibilityElement && $0.accessibilityLabel == "Complete the word"
                })
            #expect(complete.accessibilityActivate())
            try await Task.sleep(for: .milliseconds(700))
            let elements = ScreenAudit.elements(in: window)
            let safe = window.bounds.inset(by: window.safeAreaInsets)
            let size = GameOverAKeyboardOnItsSide.size
            let room = (safe.midY - size.height / 2 - 1)...(safe.midY + size.height / 2 + 1)
            let line = try #require(elements.first { $0.label == "Command" }).frame
            let send = try #require(elements.first { $0.label == "Send" }).frame
            #expect(abs(line.midY - send.midY) < 4, "Send at \(send), not beside the line at \(line)")
            for label in above.labels + ["Command", "Send", String(localized: .inputNoCompletion)] {
                let frame = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                #expect(room.contains(frame.minY) && room.contains(frame.maxY), "\(label) at \(frame), not in \(room)")
            }
        }
    }

    @Test(.takesKeyboardTurn) func aScriptsButtonsWaitForTheKeyboardToGoWithThePhoneOnItsSide() async throws {
        let context = try ScreenHost.context()
        context.game.buttonBars([
            ButtonBar(id: 1, name: "moves", place: "top", buttons: [BarButton(id: 2, name: "kick rat")])
        ])
        // What is told of the keyboard is asked for first, as it listens from then
        #expect(!PadConditions.shared.keyboardUp)
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
        _ = try await ScreenHost.show(GameOverAKeyboardOnItsSide(context: context), .plain, ready: "Command") {
            #expect(!$0.contains { $0.label == "kick rat" }, "the text's room is the button's")
            NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil)
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            try await until("the button is back") {
                ScreenAudit.elements(in: window).contains { $0.label == "kick rat" }
            }
        }
    }

    @Test func theGamesLastLinesLeaveTheScriptsRowsTheirRoomWithThePhoneOnItsSide() async throws {
        let context = try ScreenHost.context()
        context.game.line("The wind moves the leaves.", runs: [], isPrompt: false, time: 0, lineId: 0)
        for height in [UserInterfaceSizeClass.regular, .compact] {
            let page = VStack {
                Text(verbatim: "Page")
                GameStrip(game: context.game, place: .overSearch) {}
            }
            .environment(\.verticalSizeClass, height)
            let (elements, _) = try await ScreenHost.show(page, .plain, ready: "Page")
            let strip = elements.contains { $0.label == String(localized: .scriptsBackToGame) }
            #expect(strip == (height == .regular), "\(height)")
        }
    }

    @Test(.takesKeyboardTurn) func aLineOfTheGamesTextShowsOverTheKeyboardAtTheLargestTextOnItsSide() async throws {
        let context = try ScreenHost.context()
        let suggestions = CommandSuggestions.state(for: context.game.name)
        suggestions.pin("look")
        defer { CommandSuggestions.forget(context.game.name) }
        context.game.line("A rat attacks!", runs: [], isPrompt: false, time: 0, lineId: 0)
        // What is told of the keyboard is asked for first, as it listens from then
        #expect(!PadConditions.shared.keyboardUp)
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
        let screen = GameOverAKeyboardOnItsSide(context: context)
        _ = try await ScreenHost.show(screen, .largestText, ready: "A rat attacks!") { elements in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            let top = window.bounds.inset(by: window.safeAreaInsets).midY - GameOverAKeyboardOnItsSide.size.height / 2
            let line = try #require(elements.first { $0.label == "Command" }, "\(elements)").frame
            let send = try #require(elements.first { $0.label == "Send" }, "\(elements)").frame
            let text = try #require(elements.first { $0.label == "A rat attacks!" }, "\(elements)").frame
            // The space over a line's letters may be cut
            let room = min(line.minY, send.minY) - top
            #expect(room >= text.height - 4, "\(room) points for a line of \(text.height)")
        }
    }

    @Test func theMapsButtonsAreBesideItsSearchAtTheLargestTextOnItsSide() async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        _ = try await ScreenHost.show(LowMap(context: context, height: 232), .largestText, ready: "Area: ") {
            elements in
            let field = try #require(elements.first { $0.label == "Find a room" }, "\(elements)").frame
            for label in ["Zoom out of the map", "Zoom in on the map", "Edit the map", "Map file"] {
                let button = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                #expect(abs(button.midY - field.midY) < 6, "\(label) at \(button), the field at \(field)")
            }
            #expect(field.width > 300, "the buttons crush the field: \(field)")
        }
    }

    @Test func aRoomFoundIsInSightAtTheLargestTextOnItsSide() async throws {
        let context = try ScreenHost.context()
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
        let model = context.game.mapModel
        let screen = LowMap(context: context, height: 232)
        _ = try await ScreenHost.show(screen, .largestText, ready: "Area: ") { _ in
            try model.rooms.find("Gate")
            try await Task.sleep(for: .seconds(1))
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            let elements = ScreenAudit.elements(in: window)
            let foot = window.bounds.inset(by: window.safeAreaInsets).midY + screen.height / 2
            let room = try #require(elements.first { $0.label.hasPrefix("Gatehouse") }, "\(elements)").frame
            // Its name's line
            #expect(room.minY + 50 <= foot, "the room at \(room), the map's foot at \(foot)")
        }
    }
}
