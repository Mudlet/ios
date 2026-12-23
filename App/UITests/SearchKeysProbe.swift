import ObjectiveC
import XCTest

/// Which way of pressing Command-G reaches the app, after 6 s without a key
final class SearchKeysProbe: UITestCase {
    @MainActor
    private func presses(_ name: String, _ press: (XCUIApplication) -> Void) {
        for run in 1...2 {
            let app = launch()
            let game = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abandoned Realms'")).firstMatch
            scrollTo(game, in: app)
            game.tap()
            XCTAssertTrue(app.staticTexts["Welcome to Fake MUD!"].waitForExistence(timeout: 20))
            app.buttons["Game"].tap()
            app.buttons["Search the text"].tap()
            let field = app.textFields["Search the game's text"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.typeText("welcome")
            let probe = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'probe steps'")).firstMatch
            for number in 1...5 {
                press(app)
                Thread.sleep(forTimeInterval: 3)
                let shown = probe.exists ? probe.label : "none"
                print("PROBE \(name) run \(run) press \(number): \(shown) | value \(field.value ?? "")")
                Thread.sleep(forTimeInterval: 3)
            }
            app.terminate()
        }
    }

    @MainActor
    func testAsNow() { presses("now") { $0.pressKey("g", modifierFlags: .command) } }

    @MainActor
    func testHeldByXCTest() {
        presses("held") { app in
            app.wakeKeyboard()
            XCUIElement.perform(withKeyModifiers: .command) { _ = XCUIApplication.sendKey(0x0A) }
        }
    }

    @MainActor
    func testHeldByDeviceEvent() {
        presses("device") { app in
            app.wakeKeyboard()
            Thread.detachNewThread { MainActorBypass.command() }
            Thread.sleep(forTimeInterval: 0.2)
            _ = XCUIApplication.sendKey(0x0A)
        }
    }

    @MainActor
    func testInOneRecord() { presses("record") { _ in print("PROBE record sent \(Self.record())") } }

    /// Control-F19 and, half a second later, Command-G, in one event for XCTest to play
    @MainActor
    private static func record() -> Bool {
        guard let paths = NSClassFromString("XCPointerEventPath") as? NSObject.Type,
            let records = NSClassFromString("XCSynthesizedEventRecord") as? NSObject.Type
        else { return false }
        typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        typealias Make = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>
        typealias MakeNamed = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>
        typealias Key = @convention(c) (AnyObject, Selector, NSString, UInt64, Double) -> Void
        typealias Add = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias Play = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Bool
        func method(_ type: AnyClass, _ name: String) -> (IMP, Selector)? {
            let selector = NSSelectorFromString(name)
            guard let found = class_getInstanceMethod(type, selector) else {
                print("PROBE no \(name)")
                return nil
            }
            return (method_getImplementation(found), selector)
        }
        guard let make = method(paths, "initForTextInput"), let key = method(paths, "typeKey:modifiers:atOffset:"),
            let named = method(records, "initWithName:"), let add = method(records, "addPointerEventPath:"),
            let play = method(records, "synthesizeWithError:"),
            let alloc = class_getClassMethod(NSObject.self, NSSelectorFromString("alloc"))
        else { return false }
        let allocate = unsafeBitCast(method_getImplementation(alloc), to: Alloc.self)
        let path = unsafeBitCast(make.0, to: Make.self)(
            allocate(paths, NSSelectorFromString("alloc")).takeUnretainedValue(), make.1
        ).takeUnretainedValue()
        let press = unsafeBitCast(key.0, to: Key.self)
        press(path, key.1, XCUIKeyboardKey.F19.rawValue as NSString, UInt64(XCUIElement.KeyModifierFlags.control.rawValue), 0)
        press(path, key.1, "g", UInt64(XCUIElement.KeyModifierFlags.command.rawValue), 0.5)
        let record = unsafeBitCast(named.0, to: MakeNamed.self)(
            allocate(records, NSSelectorFromString("alloc")).takeUnretainedValue(), named.1, "keys"
        ).takeUnretainedValue()
        unsafeBitCast(add.0, to: Add.self)(record, add.1, path)
        return unsafeBitCast(play.0, to: Play.self)(record, play.1, nil)
    }
}

private enum MainActorBypass {
    nonisolated static func command() {
        guard let events: AnyClass = NSClassFromString("XCDeviceEvent"),
            let make = class_getClassMethod(events, NSSelectorFromString("deviceEventWithPage:usage:duration:")),
            let send = class_getInstanceMethod(XCUIDevice.self, NSSelectorFromString("performDeviceEvent:error:")),
            let shared = class_getClassMethod(XCUIDevice.self, NSSelectorFromString("sharedDevice"))
        else { return print("PROBE no device events") }
        typealias Make = @convention(c) (AnyClass, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?
        typealias Send = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutableRawPointer?) -> Bool
        typealias Shared = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        let device = unsafeBitCast(method_getImplementation(shared), to: Shared.self)(
            XCUIDevice.self, method_getName(shared)
        ).takeUnretainedValue()
        let made = unsafeBitCast(method_getImplementation(make), to: Make.self)(
            events, method_getName(make), 0x07, 0xE3, 0.6)
        guard let event = made?.takeUnretainedValue() else { return }
        let sent = unsafeBitCast(method_getImplementation(send), to: Send.self)(
            device, method_getName(send), event, nil)
        print("PROBE command held \(sent)")
    }
}
