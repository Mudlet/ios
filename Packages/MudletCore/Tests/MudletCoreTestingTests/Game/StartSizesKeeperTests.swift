import Foundation
import MudletCore
import MudletCoreTesting
import Testing

// What the game screen measured, given to the engine before a profile opens and kept for the app's next run
@MainActor @Suite struct StartSizesKeeperTests {
    private let defaults = UserDefaults(suiteName: "StartSizesKeeperTests-\(UUID().uuidString)")!
    private let portrait = StartSizesKeeper.window(width: 402.0, height: 874.0, textSize: 14, dynamicType: "large")
    private let landscape = StartSizesKeeper.window(width: 874.0, height: 402.0, textSize: 14, dynamicType: "large")
    private let window = UUID()
    private let device = MainWindowDevice(coarsePointer: true, hover: false, devicePixelRatio: 3, pixelScale: 1.25)

    private func measured() -> StartSizesKeeper {
        let keeper = StartSizesKeeper(defaults: defaults)
        keeper.keep(screen: StartSizes.Screen(columns: 46, rows: 40), in: portrait)
        keeper.keep(mainWindow: Size(width: 1693, height: 795), in: portrait)
        keeper.keep(device: device, in: portrait)
        return keeper
    }

    @Test func theSizesMeasuredInTheWindowAreGiven() {
        let keeper = measured()
        keeper.uses(portrait, as: window)
        let control = FakeEngineControl(host: nil)
        keeper.give(to: control)
        #expect(control.startScreenSize == Size(width: 46, height: 40))
        #expect(control.startMainWindowSize == Size(width: 1693, height: 795))
        #expect(control.startMainWindowDevice == device)
    }

    @Test func thoseOfAnotherWindowAreNot() {
        let keeper = measured()
        keeper.uses(landscape, as: window)
        let control = FakeEngineControl(host: nil)
        keeper.give(to: control)
        #expect(control.startScreenSize == .zero)
        #expect(control.startMainWindowSize == .zero)
    }

    @Test func thoseOfAnotherFontAreNot() {
        let keeper = measured()
        let ubuntu = StartSizesKeeper.window(
            width: 402, height: 874, textSize: 14, dynamicType: "large", font: .ubuntuMono)
        keeper.uses(ubuntu, as: window)
        let control = FakeEngineControl(host: nil)
        keeper.give(to: control)
        #expect(control.startScreenSize == .zero)
    }

    // An engine that starts may bring games back before the app has drawn a window
    @Test func theNextRunGivesThemBeforeItHasAWindow() {
        _ = measured()
        let control = FakeEngineControl(host: nil)
        StartSizesKeeper(defaults: defaults).give(to: control)
        #expect(control.startScreenSize == Size(width: 46, height: 40))
        #expect(control.startMainWindowDevice == device)
    }

    // The engine takes a shown game's sizes, which its docks narrow, for the next profile's
    @Test func theyAreGivenBeforeEachOpen() {
        let keeper = measured()
        keeper.uses(portrait, as: window)
        let control = FakeEngineControl(host: nil)
        keeper.give(to: control)
        control.setStartScreenSize(columns: 20, rows: 40)
        control.setStartMainWindowSize(width: 900, height: 795)
        keeper.give(to: control)
        #expect(control.startScreenSize == Size(width: 46, height: 40))
        #expect(control.startMainWindowSize == Size(width: 1693, height: 795))
    }

    // An iPad's two windows are both in use, side by side
    @Test func theWindowThatAsksDecides() {
        let keeper = measured()
        let other = UUID()
        keeper.uses(portrait, as: window)
        keeper.uses(landscape, as: other)
        keeper.keep(screen: StartSizes.Screen(columns: 90, rows: 20), in: landscape)
        let control = FakeEngineControl(host: nil)
        keeper.give(to: control, for: other)
        #expect(control.startScreenSize == Size(width: 90, height: 20))
        keeper.give(to: control, for: window)
        #expect(control.startScreenSize == Size(width: 46, height: 40))
    }
}
