import ObjectiveC
import XCTest

/// Keys of a hardware keyboard, pressed so that they reach the app: `typeKey` returns as if they had where the
/// simulator drops them. In run 50897321323 UIKit's first method of a key event was not called for the first key after
/// a launch, nor for any Escape or Return pressed alone, whatever had the focus.
extension XCUIApplication {
    /// The simulator attaches its keyboard on a key, and loses that key, or with a text field focused only its
    /// modifiers, so that Command-G types a "g": a key that does nothing with Control or without it, and the one meant
    /// soon after, before the simulator takes the keyboard away again
    @MainActor
    private func wakeKeyboard() {
        typeKey(.F19, modifierFlags: .control)
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Presses a letter, a digit or "?", with modifiers held, as Command and "e", or alone, as with the focus on
    /// something that takes no text, where `typeKey` delivers nothing
    @MainActor
    func pressKey(
        _ key: String, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // A keyboard's own way to it, which the simulator's US layout reads back
        let shift: XCUIElement.KeyModifierFlags = key == "?" ? .shift : []
        press(Self.usage(key), holding: modifierFlags.union(shift), file: file, line: line)
    }

    /// Presses a key that types nothing, alone or with modifiers held
    @MainActor
    func pressKey(
        _ key: XCUIKeyboardKey, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        press(Self.usage(key), holding: modifierFlags, file: file, line: line)
    }

    /// XCTest holds the modifiers, and the key goes as one alone does. `typeKey` with modifiers looks for the app and
    /// what may interrupt it before it presses, up to 1.6 s after `wakeKeyboard`'s key, when the simulator can have
    /// taken the keyboard away again: in run 51343853597 it lost the first Command-G after a launch once in ten presses
    /// on an iPhone and once on an iPad, and this none
    @MainActor
    private func press(
        _ usage: UInt32?, holding modifiers: XCUIElement.KeyModifierFlags, file: StaticString, line: UInt
    ) {
        guard let usage else {
            XCTFail("no HID usage listed for this key", file: file, line: line)
            return
        }
        wakeKeyboard()
        var sent = false
        if modifiers.isEmpty {
            sent = Self.sendKey(usage)
        } else {
            XCUIElement.perform(withKeyModifiers: modifiers) { sent = Self.sendKey(usage) }
        }
        XCTAssertTrue(sent, "the key could not be sent to the simulator", file: file, line: line)
    }

    /// The key's usage on USB HID's keyboard page, which has the digits from 1, and 0 after 9
    private static func usage(_ key: String) -> UInt32? {
        let keys = Array("abcdefghijklmnopqrstuvwxyz1234567890").map(String.init)
        return key == "?" ? 0x38 : keys.firstIndex(of: key).map { 0x04 + UInt32($0) }
    }

    private static func usage(_ key: XCUIKeyboardKey) -> UInt32? {
        switch key {
        case .return: 0x28
        case .escape: 0x29
        case .tab: 0x2B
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
