import XCTest

/// A probe, never to be merged: a key over the keyboard held for a second while its touch is cancelled, in each way
/// TouchCanceller has, and by the system's own gesture
final class CancelledTouchUITests: UITestCase {
    @MainActor
    private func held(_ way: String) {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTestScreen", "luaField", "-cancelTouch", way] + Self.reset
        app.launch()
        let field = app.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        field.typeText("x")
        print("CANCELWAY \(way) from \(Date())")
        if way == "system" {
            // The home gesture begins on the key: up from the screen's foot over it
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.998))
                .press(
                    forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                    withVelocity: .fast, thenHoldForDuration: 0.3)
        } else if way == "nolift" || way == "nolift2" {
            let frame = app.buttons["("].frame
            Self.touchWithoutLift(at: CGPoint(x: frame.midX, y: frame.midY), moving: way == "nolift2")
        } else if way == "quick" {
            app.buttons["("].tap()
        } else {
            app.buttons["("].press(forDuration: 1)
        }
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        print("CANCELWAY \(way) to \(Date()), typed \(field.exists ? String(describing: field.value) : "no field")")
        XCTAssertEqual(field.value as? String, "x(", "the tap was lost")
    }

    @MainActor func test1None() { held("none") }
    @MainActor func test2Quick() { held("quick") }
    @MainActor func test4All() { held("all") }
    @MainActor func test7System() { held("system") }
    @MainActor func test8NoLift() { held("nolift") }
    @MainActor func test9NoLiftMoving() { held("nolift2") }

    /// A touch XCTest puts down for 0.05 s and never lifts, made with the classes its own taps are made with
    @MainActor
    private static func touchWithoutLift(at point: CGPoint, moving: Bool) {
        typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        typealias InitTouch = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Unmanaged<AnyObject>
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Void
        typealias InitRecord = @convention(c) (AnyObject, Selector, NSString, Int) -> Unmanaged<AnyObject>
        typealias Synthesize =
            @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool
        guard let pathClass = NSClassFromString("XCPointerEventPath"),
            let recordClass = NSClassFromString("XCSynthesizedEventRecord")
        else { return XCTFail("no classes") }
        let send = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!
        for (kind, name) in [
            (pathClass, "initForTouchAtPoint:offset:"), (pathClass, "moveToPoint:atOffset:"),
            (recordClass, "initWithName:interfaceOrientation:"), (recordClass, "addPointerEventPath:"),
            (recordClass, "synthesizeWithError:"),
        ] where class_getInstanceMethod(kind, NSSelectorFromString(name)) == nil {
            return XCTFail("no \(name)")
        }
        let alloc = unsafeBitCast(send, to: Alloc.self)
        let rawPath = alloc(pathClass, NSSelectorFromString("alloc")).takeUnretainedValue()
        let path = unsafeBitCast(send, to: InitTouch.self)(
            rawPath, NSSelectorFromString("initForTouchAtPoint:offset:"), point, 0
        ).takeUnretainedValue()
        if moving {
            unsafeBitCast(send, to: Move.self)(path, NSSelectorFromString("moveToPoint:atOffset:"), point, 0.05)
        }
        let rawRecord = alloc(recordClass, NSSelectorFromString("alloc")).takeUnretainedValue()
        let record = unsafeBitCast(send, to: InitRecord.self)(
            rawRecord, NSSelectorFromString("initWithName:interfaceOrientation:"), "no lift", 1
        ).takeUnretainedValue()
        _ = record.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
        var error: NSError?
        let made = unsafeBitCast(send, to: Synthesize.self)(
            record, NSSelectorFromString("synthesizeWithError:"), &error)
        print("CANCELWAY synthesized \(made) \(String(describing: error))")
    }
}
