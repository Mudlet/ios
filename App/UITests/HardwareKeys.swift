import ObjectiveC
import XCTest

/// Keys of a hardware keyboard, pressed so that they reach the app: `typeKey` returns as if they had where the
/// simulator drops them. In run 50897321323 UIKit's first method of a key event was not called for the first key after
/// a launch, nor for any Escape or Return pressed alone, whatever had the focus.
extension XCUIApplication {
    /// The simulator attaches its keyboard on a key, and loses that key, or with a text field focused only its
    /// modifiers, so that Command-G types a "g". So the keyboard is attached first. `typeKey` takes it away about a
    /// second after its key; a key pressed alone leaves it, so there `typeKey` first presses one that does nothing with
    /// Control or without it. Not before a key with modifiers, which may then come as the keyboard goes
    ///
    /// Of the first Command keys after a launch, none of 305 was lost with the keyboard attached alone (runs
    /// 51912639295, 51940036498, 51947914057, 51953585972 and 51983514684), and 4 of 120 after F19 alone. After both,
    /// none of 181 there, but one in run 51932106976, 1.2 s after its F19. Of later ones, 0.9 s or more after the last,
    /// none of 256 was lost in run 51983514684 with the keyboard attached alone
    @MainActor
    private func wakeKeyboard(for modifierFlags: XCUIElement.KeyModifierFlags) {
        // Attached already, until a key `typeKey` types
        if launchArguments.contains(UITestCase.lastingKeyboard[0]) { return }
        Self.attachKeyboard()
        if modifierFlags.isEmpty { typeKey(.F19, modifierFlags: .control) }
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// By UIKit's private call, as the app does for `UITestCase.lastingKeyboard`: should a new iOS lose it, the press
    /// fails rather than passing for one that did nothing
    @MainActor
    private static func attachKeyboard() {
        let path = "/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices"
        guard let library = dlopen(path, RTLD_NOW), let symbol = dlsym(library, "GSEventSetHardwareKeyboardAttached")
        else {
            XCTFail("no call to attach a keyboard")
            return
        }
        typealias Attach = @convention(c) (Bool, UInt32) -> Void
        unsafeBitCast(symbol, to: Attach.self)(true, 0)
    }

    /// Presses a key that types: with modifiers held, as Command and "e", or a letter alone, as with the focus on
    /// something that takes no text, where `typeKey` delivers nothing
    @MainActor
    func pressKey(
        _ key: String, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        wakeKeyboard(for: modifierFlags)
        guard modifierFlags.isEmpty else {
            typeKey(key, modifierFlags: modifierFlags)
            return
        }
        let letters = Array("abcdefghijklmnopqrstuvwxyz").map(String.init)
        send(letters.firstIndex(of: key).map { 0x04 + UInt32($0) }, file: file, line: line)
    }

    /// Holds a key that types nothing down for `seconds`, repeating as iOS repeats it
    @MainActor
    func holdKey(_ key: XCUIKeyboardKey, for seconds: Double, file: StaticString = #filePath, line: UInt = #line) {
        wakeKeyboard(for: [])
        send(Self.usage(key), for: seconds, file: file, line: line)
    }

    /// Presses a key that types nothing, alone or with modifiers held
    @MainActor
    func pressKey(
        _ key: XCUIKeyboardKey, modifierFlags: XCUIElement.KeyModifierFlags = [], file: StaticString = #filePath,
        line: UInt = #line
    ) {
        wakeKeyboard(for: modifierFlags)
        guard modifierFlags.isEmpty else {
            typeKey(key, modifierFlags: modifierFlags)
            return
        }
        send(Self.usage(key), file: file, line: line)
    }

    /// Presses the number pad's 8
    @MainActor
    func pressKeypad8(file: StaticString = #filePath, line: UInt = #line) {
        wakeKeyboard(for: [])
        send(0x60, file: file, line: line)
    }

    /// Shift-Command-H, the app's Help menu's key (`GameShortcuts`)
    @MainActor
    func pressHelpKey(file: StaticString = #filePath, line: UInt = #line) {
        pressKey("h", modifierFlags: [.shift, .command], file: file, line: line)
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

    /// Command-R held for `seconds`
    @MainActor
    func holdReconnect(for seconds: Double, file: StaticString = #filePath, line: UInt = #line) {
        hold(.command) { self.send(0x15, for: seconds, file: file, line: line) }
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
    private func send(_ usage: UInt32?, for seconds: Double = 0.05, file: StaticString, line: UInt) {
        guard let usage else {
            XCTFail("no HID usage listed for this key", file: file, line: line)
            return
        }
        XCTAssertTrue(
            Self.sendKey(usage, for: seconds), "the key could not be sent to the simulator", file: file, line: line)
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
    private static func sendKey(_ usage: UInt32, for seconds: Double) -> Bool {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:"))
        else { return false }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        let keyboardPage: UInt32 = 0x07
        let made = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), keyboardPage, usage, seconds)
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
