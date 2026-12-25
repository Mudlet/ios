import ObjectiveC
import XCTest

/// Keys of a hardware keyboard, pressed so that they reach the app: `typeKey` returns as if they had where the
/// simulator drops them. In run 50897321323 UIKit's first method of a key event was not called for the first key after
/// a launch, nor for any Escape or Return pressed alone, whatever had the focus.
extension XCUIApplication {
    /// The simulator attaches its keyboard on a key, and loses that key, or with a text field focused only its
    /// modifiers, so that Command-G types a "g": a key that does nothing with Control or without it, and the one meant
    /// soon after, before the simulator takes the keyboard away again
    ///
    /// Not sure: on an iPad the first Command-F after a launch was lost in one of 12 presses, all of it, Command too, and
    /// four other ways were no surer. Of 12 each in run 51405700345: F19 alone as a hardware press (`sendKey`) with
    /// `typeKey` at once after it lost 12; F19 and then "f", both hardware presses while `perform(withKeyModifiers:)`
    /// held Command, 12; and F19 pressed twice a second while `typeKey` ran, 5. This way and then the key as a hardware
    /// press while Command is held lost none of 20 in run 51343853597, where this lost 2, but Command-G and Command-F in
    /// 51363819674, and it returns some 10 s late, after a notice a test looks for has gone. In a game, this lost none of
    /// 270 presses in run 51529145405, 27 of them the first after a launch, nor did a keyboard kept attached, of 500
    @MainActor
    private func wakeKeyboard() {
        // Attached already, until a key `typeKey` types
        if launchArguments.contains(UITestCase.lastingKeyboard[0]) { return }
        typeKey(.F19, modifierFlags: .control)
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Presses a key that types: with modifiers held, as Command and "e", or a letter alone, as with the focus on
    /// something that takes no text, where `typeKey` delivers nothing
    @MainActor
    func pressKey(
        _ key: String, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        wakeKeyboard()
        guard modifierFlags.isEmpty else {
            typeKey(key, modifierFlags: modifierFlags)
            return
        }
        let letters = Array("abcdefghijklmnopqrstuvwxyz").map(String.init)
        send(letters.firstIndex(of: key).map { 0x04 + UInt32($0) }, file: file, line: line)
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
        send(Self.usage(key), file: file, line: line)
    }

    /// Command-[, iPadOS's Back, for a test that looks at the focus after it, as `pressKeyKeepingFocus`
    @MainActor
    func goBackKeepingFocus(file: StaticString = #filePath, line: UInt = #line) {
        hold(.command) { self.send(0x2F, file: file, line: line) }
    }

    /// Presses a key with modifiers held, for a test that looks at the focus after it: `typeKey` takes away the keyboard
    /// `UITestCase.lastingKeyboard` keeps attached, and iPadOS then drops the focus. It returns late, some 10 s
    @MainActor
    func pressKeyKeepingFocus(
        _ key: XCUIKeyboardKey, modifierFlags: XCUIElement.KeyModifierFlags, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        hold(modifierFlags) { self.send(Self.usage(key), file: file, line: line) }
    }

    @MainActor
    private func hold(_ flags: XCUIElement.KeyModifierFlags, _ press: () -> Void) {
        XCUIElement.perform(withKeyModifiers: flags) {
            Thread.sleep(forTimeInterval: 0.5)
            press()
            // Taken before the modifiers are let go
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    @MainActor
    private func send(_ usage: UInt32?, file: StaticString, line: UInt) {
        guard let usage else {
            XCTFail("no HID usage listed for this key", file: file, line: line)
            return
        }
        XCTAssertTrue(Self.sendKey(usage), "the key could not be sent to the simulator", file: file, line: line)
    }

    /// The key's usage on USB HID's keyboard page
    private static func usage(_ key: XCUIKeyboardKey) -> UInt32? {
        switch key {
        case .return: 0x28
        case .delete: 0x2A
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

extension UITestCase {
    /// Presses an arrow until the row that says `name` has the focus, a few times at most
    @MainActor
    func walk(
        _ key: XCUIKeyboardKey, to name: String, in app: XCUIApplication, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        for _ in 0..<8 where !row.exists || !row.hasFocus { app.pressKey(key) }
        XCTAssertTrue(row.exists && row.hasFocus, "the arrows reach \(name)", file: file, line: line)
    }
}
