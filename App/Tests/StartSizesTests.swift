import Foundation
import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The sizes a game's screen measures, given to the engine before the next game opens
@MainActor @Suite struct StartSizesTests {
    /// Waits until it holds, as the simulator stops for seconds at a time on CI
    private func until(_ what: Comment, _ holds: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(30)
        while !holds() {
            try #require(ContinuousClock.now < end, what)
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func hasBar(_ view: UIView) -> Bool {
        view is UINavigationBar || view.subviews.contains { hasBar($0) }
    }

    @Test func aGameOpenedAfterAnotherStartsWithWhatThatOnesScreenMeasured() async throws {
        let defaults = try #require(UserDefaults(suiteName: "StartSizesTests-\(UUID().uuidString)"))
        let control = FakeEngineControl(host: nil)
        let engine = AppEngine(
            passwords: PasswordStore(items: MemorySecrets()), control: control,
            settings: AppSettings(store: MemorySettingsStore()), defaults: defaults)
        control.host = engine
        try engine.save(Profile(name: "First", host: "fake.example", port: 4000), password: nil)
        try engine.save(Profile(name: "Second", host: "fake.example", port: 4000), password: nil)

        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: RootView(engine: engine).environment(\.scenePhase, .active))
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        // RootView shows a game connected while it is up, not one connected before it first drew
        try await until("the profile list is drawn") { hasBar(window) }
        let first = try #require(try engine.connect("First"))
        #expect(control.startScreenSize == .zero, "nothing measured yet")
        // As the engine tells it, by which the layout knows how wide a character of Mudlet's is
        first.mainArea(
            MainArea(
                size: Size(width: 800, height: 600), grid: Size(width: 100, height: 30),
                textRect: Rect(x: 0, y: 0, width: 800, height: 600)))
        func kept() -> StartSizes? { StartSizes.decode(defaults.string(forKey: StartSizes.storedKey)) }
        try await until("the console is measured") { kept()?.screen != nil }
        try await until("the main window is measured") { kept()?.mainWindow != nil && kept()?.device != nil }

        _ = try engine.connect("Second")
        #expect(control.startScreenSize.width > 10)
        #expect(control.startScreenSize.height > 5)
        #expect(control.startMainWindowSize.width > 100)
        #expect(control.startMainWindowDevice.devicePixelRatio == Double(scene.screen.scale))
    }
}
