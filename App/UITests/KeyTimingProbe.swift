import ObjectiveC
import XCTest

/// A probe, never to be merged: which way a shortcut, and a key alone, reach the app as the first after a launch
final class KeyTimingProbe: UITestCase {
    private static let f19: UInt32 = 0x6E

    @MainActor
    private func presses(_ name: String, _ press: (XCUIApplication) -> Void) {
        var lost = 0
        for turn in 1...12 {
            let shown = launch()
            shown.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch.tap()
            XCTAssertTrue(shown.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 20))
            shown.textFields["Command"].tap()
            Self.say("\(name) \(turn) begins")
            press(shown)
            Self.say("\(name) \(turn) ends")
            let came = shown.textFields["Search the game's text"].waitForExistence(timeout: 5)
            if !came { lost += 1 }
            Self.say("\(name) \(turn): \(came ? "came" : "LOST"), the line holds \(shown.textFields["Command"].value ?? "")")
        }
        print("KEYPROBE \(name): \(lost) lost of 12")
    }

    nonisolated private static func say(_ text: String) {
        print("KEYPROBE \(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(text)")
    }

    // As main presses it
    @MainActor func testNow() {
        presses("now") { app in
            app.typeKey(.F19, modifierFlags: .control)
            Thread.sleep(forTimeInterval: 0.5)
            app.typeKey("f", modifierFlags: .command)
        }
    }

    // The keyboard woken inside the hold, by a hardware press, which waits for nothing
    @MainActor func testWokenInTheHold() {
        presses("woken in the hold") { _ in
            XCUIElement.perform(withKeyModifiers: .command) {
                Self.say("held")
                _ = XCUIApplication.sendKey(Self.f19)
                Self.say("woken")
                Thread.sleep(forTimeInterval: 0.5)
                _ = XCUIApplication.sendKey(0x09)
                Self.say("sent")
            }
        }
    }

    // The keyboard kept awake by a key that does nothing, twice a second, while typeKey takes its time
    @MainActor func testKeptAwake() {
        presses("kept awake") { app in
            let done = XCTestExpectation()
            let stop = Stop()
            Thread.detachNewThread {
                while !stop.now {
                    KeyThread.send(Self.f19)
                    Thread.sleep(forTimeInterval: 0.4)
                }
                done.fulfill()
            }
            Thread.sleep(forTimeInterval: 0.6)
            app.typeKey("f", modifierFlags: .command)
            stop.now = true
            _ = XCTWaiter.wait(for: [done], timeout: 5)
        }
    }

    // No pause between the two
    @MainActor func testWithNoPause() {
        presses("no pause") { app in
            _ = XCUIApplication.sendKey(Self.f19)
            app.typeKey("f", modifierFlags: .command)
        }
    }
}

final class Stop: @unchecked Sendable { var now = false }

enum KeyThread {
    nonisolated static func send(_ usage: UInt32) {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:")),
            let shared = class_getClassMethod(XCUIDevice.self, NSSelectorFromString("sharedDevice"))
        else { return print("KEYPROBE no device events") }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        typealias Shared = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        let device = unsafeBitCast(method_getImplementation(shared), to: Shared.self)(
            XCUIDevice.self, method_getName(shared)
        ).takeUnretainedValue()
        let made = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), 0x07, usage, 0.05)
        guard let event = made?.takeUnretainedValue() else { return }
        _ = unsafeBitCast(method_getImplementation(send), to: Send.self)(device, method_getName(send), event, nil)
    }
}
