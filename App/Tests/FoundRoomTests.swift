import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The search for rooms over the map, and the room picked of those it found
@MainActor
struct FoundRoomTests {
    @Test func theRoomsFoundCoverNoMoreThanTheyNeedAndTheOnePickedIsClearOfItsCard() async throws {
        let engine = FakeEngine()
        let game = GameSession(name: "Fake", engine: engine, app: AppSettings(store: MemorySettingsStore()))
        engine.frontend = game
        engine.map = FakeMapSession(map: .demo)
        let model = game.mapModel
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // On an iPad too, whose card is beside the room
        window.traitOverrides.horizontalSizeClass = .compact
        window.traitOverrides.verticalSizeClass = .regular
        window.rootViewController = UIHostingController(rootView: MapScreen(model: model))
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await until("the map is drawn") { model.mover.view != nil }

        try model.rooms.find("Inn")
        #expect(model.rooms.search?.rooms.count == 2)
        func list(in view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap { list(in: $0) }.first
        }
        try await until("two rooms leave the rest of the map in view") {
            (50..<300).contains(list(in: window)?.bounds.height ?? 0)
        }

        let whole = try #require(model.frame?.size.height)
        model.showFound(9)
        #expect(model.rooms.room?.id == 9)
        try await until("the map keeps to what its card leaves of it, with the room in its middle") {
            guard let height = model.frame?.size.height, height < whole - 80,
                let place = model.mover.view?.rooms.first(where: { $0.id == 9 })
            else { return false }
            return abs(model.mover.shown(place).y - Double(height) / 2) < 2
        }
        model.rooms.close()
        try await until("the whole map again") { model.frame?.size.height == whole }
    }

    private func until(_ what: Comment, _ done: @MainActor () -> Bool) async throws {
        for _ in 0..<100 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record(what)
    }
}
