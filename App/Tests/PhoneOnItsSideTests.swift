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

/// The map in front in what the title and the input line leave of the smallest iPhone on its side, the keyboard down
private struct MapOnItsSide: View {
    let context: UITestScreens.Context
    static let size = CGSize(width: 667, height: 252)
    /// An iPhone 17's at the largest text
    static let lowest: CGFloat = 239
    var height = size.height

    var body: some View {
        MapScreen(model: context.game.mapModel)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, .compact)
            .frame(width: Self.size.width, height: height)
    }
}

/// The map in front of a phone that is turned, or whose keyboard comes up
private struct TurnedMap: View {
    @MainActor @Observable
    final class Turn {
        var onItsSide = false
        var keyboard: CGFloat = 0
    }
    let context: UITestScreens.Context
    let turn: Turn

    var body: some View {
        let size = turn.onItsSide ? MapOnItsSide.size : CGSize(width: 375, height: 462)
        MapScreen(model: context.game.mapModel)
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.verticalSizeClass, turn.onItsSide ? .compact : .regular)
            // From the top, as in the game: too high a row goes over what is under it, and not half of that over it
            .frame(width: size.width, height: size.height - turn.keyboard, alignment: .top)
    }
}

@MainActor
private func shownWindow() throws -> UIWindow {
    let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
    return try #require(windows.first)
}

@MainActor
private func demoMapContext() throws -> UITestScreens.Context {
    let context = try ScreenHost.context()
    try #require(context.game.engine as? FakeEngine).map = FakeMapSession(map: .demo)
    return context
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
            let window = try shownWindow()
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
            let window = try shownWindow()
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
            let window = try shownWindow()
            let top = window.bounds.inset(by: window.safeAreaInsets).midY - GameOverAKeyboardOnItsSide.size.height / 2
            let line = try #require(elements.first { $0.label == "Command" }, "\(elements)").frame
            let send = try #require(elements.first { $0.label == "Send" }, "\(elements)").frame
            let text = try #require(elements.first { $0.label == "A rat attacks!" }, "\(elements)").frame
            // The space over a line's letters may be cut
            let room = min(line.minY, send.minY) - top
            #expect(room >= text.height - 4, "\(room) points for a line of \(text.height)")
        }
    }

    @Test func aRoomsWalkHereIsInSightWithThePhoneOnItsSideAndItsCardIsClearOfTheRest() async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        _ = try await ScreenHost.show(MapOnItsSide(context: context), .plain, ready: "Area: ") { _ in
            let window = try shownWindow()
            let map = try #require(model.frame?.size.width)
            try model.rooms.find("Inn")
            model.showFound(9)
            model.rooms.closeSearch()
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            func frame(_ start: String) throws -> CGRect {
                try #require(elements.first { $0.label.hasPrefix(start) }, "no \(start) among \(elements)").frame
            }
            let safe = window.bounds.inset(by: window.safeAreaInsets)
            let foot = safe.midY + MapOnItsSide.size.height / 2
            let walk = try frame("Walk here")
            #expect(walk.maxY <= foot, "Walk here at \(walk), the map's foot at \(foot)")
            let close = try frame("Close the room")
            let card = close.union(walk)
            for other in ["Area: ", "Map info"] {
                #expect(try !frame(other).intersects(card), "\(other) under the card at \(card)")
            }
            #expect(card.minX > window.bounds.midX, "the room found, in the map's middle, is under \(card)")
            #expect(model.frame?.size.width == map, "the map is as wide as it was")
        }
    }

    @Test(.takesKeyboardTurn) func theMapsInfoIsNotOverTheInputLineWithTheKeyboardUpOnItsSide() async throws {
        let context = try demoMapContext()
        let turn = TurnedMap.Turn()
        turn.onItsSide = true
        // Drawn before the keyboard comes: with no height the map asks for no frame, which its info comes with
        _ = try await ScreenHost.show(TurnedMap(context: context, turn: turn), .plain, ready: "Map info") { _ in
            #expect(!PadConditions.shared.keyboardUp)
            NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
            defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
            // Which leaves the map in front the search's row alone
            turn.keyboard = 200
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: try shownWindow())
            #expect(elements.contains { $0.label == "Find a room" })
            let info = elements.first { $0.label.hasPrefix("Map info") }
            #expect(info == nil, "over what is under the map, at \(info?.frame ?? .null)")
        }
    }

    // While the map is edited an open card stays as it is, or a turn would close the sheet its room is edited in
    @Test func aRoomPickedOnAnEditedMapHasItsCardWhereThePhoneIsTurnedTo() async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        let turn = TurnedMap.Turn()
        _ = try await ScreenHost.show(TurnedMap(context: context, turn: turn), .plain, ready: "Area: ") { _ in
            let window = try shownWindow()
            #expect(model.run { () throws(EngineRefusal) in try model.engine.setMapViewOnly(false) })
            try await until("the map is edited") { model.frame?.viewOnly == false }
            turn.onItsSide = true
            try await Task.sleep(for: .seconds(1))
            try model.rooms.ask(#require(model.mover.view?.playerRoom))
            try await Task.sleep(for: .seconds(1))
            let walk = try #require(ScreenAudit.elements(in: window).first { $0.label == "Walk here" }).frame
            #expect(walk.minX > window.bounds.midX, "the card is not at the side: Walk here at \(walk)")
            turn.onItsSide = false
            try await Task.sleep(for: .seconds(1))
            let upright = try #require(ScreenAudit.elements(in: window).first { $0.label == "Close the room" }).frame
            #expect(upright.minY > window.bounds.midY - 20, "the card is not at the map's foot: \(upright)")
            let area = try #require(
                ScreenAudit.elements(in: window).first { $0.label.hasPrefix("Area: ") }, "no area"
            ).frame
            #expect(area.maxY <= upright.minY, "the area at \(area) under the card, whose top is by \(upright)")
        }
    }

    @Test(arguments: [ScreenHost.Variant.plain, .rightToLeft])
    func aRoomsCardGoesFromOverItsRoomAndAgainAsTheMapIsMovedUnderIt(_ variant: ScreenHost.Variant) async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        _ = try await ScreenHost.show(MapOnItsSide(context: context), variant, ready: "Area: ") { _ in
            let window = try shownWindow()
            @MainActor func close() throws -> CGRect {
                try #require(ScreenAudit.elements(in: window).first { $0.label == "Close the room" }, "no card").frame
            }
            // East of the player, who is in the map's middle
            try model.rooms.ask(3)
            try await Task.sleep(for: .seconds(1))
            #expect(try close().maxX < window.bounds.midX, "the card is over the Kitchen")
            let size = try #require(model.frame).size
            let middle = MapPoint(Double(size.width) / 2, Double(size.height) / 2)
            _ = try model.mover.move(
                dx: -Double(size.width) / 4, dy: 0, zoom: 1, about: middle, middle: middle, now: true)
            try await Task.sleep(for: .seconds(1))
            #expect(try close().minX > window.bounds.midX, "the card is over the Kitchen, moved to the map's left")
        }
    }

    @Test func anExitWaitingForItsRoomHasTheMapWithoutTheCardOnItsSide() async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        _ = try await ScreenHost.show(MapOnItsSide(context: context), .plain, ready: "Area: ") { _ in
            let window = try shownWindow()
            #expect(model.run { () throws(EngineRefusal) in try model.engine.setMapViewOnly(false) })
            try await until("the map is edited") { model.frame?.viewOnly == false }
            try model.rooms.ask(1)
            try await Task.sleep(for: .seconds(1))
            #expect(ScreenAudit.elements(in: window).contains { $0.label == "Close the room" })
            model.rooms.pickExitRoom(MapRooms.ExitLink(room: 1, direction: "w", bothWays: false))
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            #expect(!elements.contains { $0.label == "Close the room" }, "the card hides rooms to pick")
            #expect(elements.contains { $0.label.hasPrefix("Area: ") }, "the room may be in another area")
            let cancel = try #require(elements.first { $0.label == "Cancel" }, "\(elements)").frame
            // Beside a card it would end just past the map's middle
            #expect(
                cancel.maxX > window.bounds.midX + MapOnItsSide.size.width / 4,
                "what asks for the room, up to \(cancel), has half the map")
            try model.rooms.link(to: 2)
            try await Task.sleep(for: .seconds(1))
            let walk = try #require(ScreenAudit.elements(in: window).first { $0.label == "Walk here" }, "no card").frame
            #expect(walk.minX > window.bounds.midX, "\(walk)")
        }
    }

    @Test func aCardOpenOnAMapOnlyViewedFollowsThePhoneAsItIsTurned() async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        let turn = TurnedMap.Turn()
        _ = try await ScreenHost.show(TurnedMap(context: context, turn: turn), .plain, ready: "Area: ") { _ in
            let window = try shownWindow()
            @MainActor func walk() throws -> CGRect {
                try #require(ScreenAudit.elements(in: window).first { $0.label == "Walk here" }, "no card").frame
            }
            let middle = window.bounds.inset(by: window.safeAreaInsets).midY
            try model.rooms.ask(1)
            try await Task.sleep(for: .seconds(1))
            let upright = try walk()
            #expect(upright.minY > middle && upright.minX < window.bounds.midX, "\(upright)")
            turn.onItsSide = true
            try await Task.sleep(for: .seconds(1))
            let side = try walk()
            #expect(side.minX > window.bounds.midX, "\(side)")
            #expect(side.maxY <= middle + MapOnItsSide.size.height / 2, "\(side)")
            turn.onItsSide = false
            try await Task.sleep(for: .seconds(1))
            #expect(try walk() == upright)
        }
    }

    @Test func whyTheEngineRefusedIsWholeBesideARoomsCardAtTheLargestText() async throws {
        let context = try demoMapContext()
        let model = context.game.mapModel
        _ = try await ScreenHost.show(MapOnItsSide(context: context), .largestText, ready: "Area: ") { _ in
            let window = try shownWindow()
            try model.rooms.ask(#require(model.mover.view?.playerRoom))
            model.refusal = "there is no way to that room"
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            let refusal = try #require(elements.first { $0.label.hasPrefix("Map: there is") }, "\(elements)").frame
            let info = try #require(elements.first { $0.label.hasPrefix("Map info") }, "\(elements)").frame
            #expect(!refusal.intersects(info), "\(refusal) over the map's info at \(info)")
        }
    }

    @Test func aRoomsCardGoesToTheMapsOtherSideOnlyFromOverTheRoom() {
        // In the middle, as the search's rooms are, it is clear of both
        for leads in [false, true] { #expect(MapScreen.cardLeads(leads, over: 0.5) == leads) }
        #expect(MapScreen.cardLeads(false, over: 0.8))
        #expect(!MapScreen.cardLeads(false, over: 0.2))
        #expect(MapScreen.cardLeads(true, over: 0.8))
        #expect(!MapScreen.cardLeads(true, over: 0.2))
    }

    // The keyboard leaves the map in front the search's row alone: the input line would be over another
    @Test func theMapsButtonsAreBesideItsSearchAtTheLargestTextOnItsSide() async throws {
        let context = try demoMapContext()
        _ = try await ScreenHost.show(MapOnItsSide(context: context), .largestText, ready: "Area: ") { elements in
            let field = try #require(elements.first { $0.label == "Find a room" }, "\(elements)").frame
            for label in ["Zoom out of the map", "Zoom in on the map", "Edit the map", "Map file"] {
                let button = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                #expect(abs(button.midY - field.midY) < 6, "\(label) at \(button), the field at \(field)")
            }
            #expect(field.width > 300, "the buttons crush the field: \(field)")
        }
    }

    // More than a search tells of, in enough areas for their buttons, with names too long for a line of the card
    private func manyRooms() throws -> UITestScreens.Context {
        let context = try ScreenHost.context()
        let rooms = (1...(RoomList.maxRooms + 1)).map {
            FakeRoom(id: $0, name: "The Common Room of the Prancing Pony", area: $0 % 3 + 1, x: $0, y: 0)
        }
        let areas = [1: "Bree", 2: "The Shire", 3: "Rivendell"]
        try #require(context.game.engine as? FakeEngine).map = FakeMapSession(
            map: FakeMap(areas: areas, rooms: rooms, player: 1))
        return context
    }

    @Test func aRoomFoundIsInSightAtTheLargestTextOnItsSide() async throws {
        let context = try manyRooms()
        let model = context.game.mapModel
        let screen = MapOnItsSide(context: context, height: MapOnItsSide.lowest)
        _ = try await ScreenHost.show(screen, .largestText, ready: "Area: ") { _ in
            let window = try shownWindow()
            let foot = window.bounds.inset(by: window.safeAreaInsets).midY + screen.height / 2
            try model.rooms.find("Common")
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            let room = try #require(elements.first { $0.label.hasPrefix("The Common Room") }, "\(elements)").frame
            // About half of its name's line
            #expect(room.minY + 30 <= foot, "the room at \(room), the map's foot at \(foot)")
        }
    }

    @Test(arguments: [ScreenHost.Variant.plain, .largestText])
    func aRoomsWalkHereIsInSightHoweverLongItsNameIsOnItsSide(_ variant: ScreenHost.Variant) async throws {
        let context = try manyRooms()
        let screen = MapOnItsSide(context: context, height: MapOnItsSide.lowest)
        _ = try await ScreenHost.show(screen, variant, ready: "Area: ") { _ in
            let window = try shownWindow()
            let foot = window.bounds.inset(by: window.safeAreaInsets).midY + screen.height / 2
            context.game.mapModel.showFound(7)
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            let walk = try #require(elements.first { $0.label == "Walk here" }, "\(elements)").frame
            // The card's own, which would cut it
            #expect(walk.maxY <= foot - 8, "Walk here at \(walk), the map's foot at \(foot)")
        }
    }

    @Test func anOpenRoomsCardIsNotOverTheMapsButtonsWithTheKeyboardUpOnItsSide() async throws {
        let context = try demoMapContext()
        let turn = TurnedMap.Turn()
        turn.onItsSide = true
        _ = try await ScreenHost.show(TurnedMap(context: context, turn: turn), .plain, ready: "Area: ") { _ in
            let window = try shownWindow()
            // In the map's middle, so that its card is on the buttons' side
            try context.game.mapModel.rooms.ask(1)
            try await Task.sleep(for: .seconds(1))
            #expect(ScreenAudit.elements(in: window).contains { $0.label == "Walk here" })
            turn.keyboard = 200
            try await Task.sleep(for: .seconds(1))
            let elements = ScreenAudit.elements(in: window)
            let file = try #require(elements.first { $0.label == "Map file" }, "\(elements)").frame
            let walk = elements.first { $0.label == "Walk here" }?.frame ?? .null
            #expect(walk.minY >= file.maxY, "Walk here at \(walk), the buttons at \(file)")
        }
    }

    // 45 points are what an iPhone SE's keyboard, input line and title leave
    @Test(.takesKeyboardTurn, arguments: [ScreenHost.Variant.plain, .largestText])
    func theMapsSearchFitsWhatTheKeyboardLeavesOnItsSide(_ variant: ScreenHost.Variant) async throws {
        let context = try demoMapContext()
        let turn = TurnedMap.Turn()
        turn.onItsSide = true
        _ = try await ScreenHost.show(TurnedMap(context: context, turn: turn), variant, ready: "Area: ") { _ in
            #expect(!PadConditions.shared.keyboardUp)
            NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
            defer { NotificationCenter.default.post(name: UIResponder.keyboardWillHideNotification, object: nil) }
            turn.keyboard = MapOnItsSide.size.height - 45
            try await Task.sleep(for: .seconds(1))
            let window = try shownWindow()
            let middle = window.bounds.inset(by: window.safeAreaInsets).midY
            let elements = ScreenAudit.elements(in: window)
            for label in ["Find a room", "Zoom in on the map", "Edit the map", "Map file"] {
                let frame = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                let room = (middle - 23.5)...(middle + 23.5)
                #expect(room.contains(frame.minY) && room.contains(frame.maxY), "\(label) at \(frame), not in \(room)")
            }
        }
    }
}
