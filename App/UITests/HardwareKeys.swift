import ObjectiveC
import XCTest

/// Keys of a hardware keyboard, pressed so that they reach the app: `typeKey` returns as if they had where the
/// simulator drops them. In run 50897321323 UIKit's first method of a key event was not called for the first key after
/// a launch, nor for any Escape or Return pressed alone, whatever had the focus.
extension XCUIApplication {
    /// The simulator attaches its keyboard on a launch's first key, which is lost: Shift, which does nothing alone
    @MainActor
    private func wakeKeyboard() {
        XCUIElement.perform(withKeyModifiers: .shift) {}
        Thread.sleep(forTimeInterval: 1)
    }

    /// Presses a key that types with modifiers held, as Command and "e"
    @MainActor
    func pressKey(_ key: String, modifierFlags: XCUIElement.KeyModifierFlags) {
        wakeKeyboard()
        typeKey(key, modifierFlags: modifierFlags)
    }

    /// Presses a key that types nothing, alone or with modifiers held
    @MainActor
    func pressKey(
        _ key: XCUIKeyboardKey, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        wakeKeyboard()
        guard modifierFlags.isEmpty else {
            typeKey(key, modifierFlags: modifierFlags)
            return
        }
        guard let usage = Self.usage(key) else {
            XCTFail("no HID usage listed for this key", file: file, line: line)
            return
        }
        XCTAssertTrue(Self.sendKey(usage), "the key could not be sent to the simulator", file: file, line: line)
    }

    /// The key's usage on USB HID's keyboard page
    private static func usage(_ key: XCUIKeyboardKey) -> UInt32? {
        switch key {
        case .return: 0x28
        case .escape: 0x29
        case .rightArrow: 0x4F
        case .leftArrow: 0x50
        case .downArrow: 0x51
        case .upArrow: 0x52
        default: nil
        }
    }

    /// Sends a key as the event a keyboard makes, which XCUIDevice sends for the device's own buttons. XCTest has no
    /// public way: should a new Xcode lose this one, the press fails rather than passing for one that did nothing
    @MainActor
    private static func sendKey(_ usage: UInt32) -> Bool {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:"))
        else { return false }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        let keyboardPage: UInt32 = 0x07
        let made = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), keyboardPage, usage, 0.05)
        guard let event = made?.takeUnretainedValue() else { return false }
        return unsafeBitCast(method_getImplementation(send), to: Send.self)(
            XCUIDevice.shared, method_getName(send), event, nil)
    }
}
