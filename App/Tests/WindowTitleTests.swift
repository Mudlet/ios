import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor
struct WindowTitleTests {
    @Test func theWindowIsNamedAfterItsGame() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let before: String? = scene.title
        defer { scene.title = before }
        let screen = UIHostingController(rootView: AnyView(Color.clear.windowTitle("Achaea")))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = screen
        window.isHidden = false
        defer { window.isHidden = true }
        try await named("Achaea", scene)
        // As SwiftUI does with the list's title
        scene.title = "Find a game"
        try await named("Achaea", scene)
        // The game closed
        screen.rootView = AnyView(Color.clear.windowTitle(nil))
        try await named("Find a game", scene)
    }

    private func named(_ name: String, _ scene: UIWindowScene) async throws {
        for _ in 0..<50 where scene.title != name { try await Task.sleep(for: .milliseconds(20)) }
        #expect(scene.title == name)
    }
}
