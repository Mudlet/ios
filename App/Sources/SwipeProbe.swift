import SwiftUI
import UIKit

/// For the test to read, on the Mac's own disk, which a simulator's app can write
func swipeTrace(_ what: String) {
    let line = "\(Date().timeIntervalSince1970) \(what)\n"
    let file = URL(fileURLWithPath: "/tmp/swipe-trace.log")
    if let handle = try? FileHandle(forWritingTo: file) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.close()
    } else {
        try? Data(line.utf8).write(to: file)
    }
}

@MainActor
enum SwipeProbe {
    static let stall = UserDefaults.standard.double(forKey: "swipeStall")

    static func start() {
        if let a = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
            let b = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.swipeSendEvent(_:)))
        {
            method_exchangeImplementations(a, b)
        }
    }
}

extension UIWindow {
    @objc fileprivate func swipeSendEvent(_ event: UIEvent) {
        let touches = event.type == .touches ? Array(event.allTouches ?? []) : []
        for touch in touches where touch.phase != .stationary {
            let x = Int(touch.location(in: nil).x)
            swipeTrace("\(touch.phase.rawValue)@\(x)x\(event.coalescedTouches(for: touch)?.count ?? 0)")
        }
        swipeSendEvent(event)
        // As a main thread busy while the finger moves
        if SwipeProbe.stall > 0, touches.contains(where: { $0.phase == .began }) {
            Thread.sleep(forTimeInterval: SwipeProbe.stall)
        }
    }
}
