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

    /// "before": busy as the finger lands, so what follows comes at once; "drop": no move is delivered; "dropEarly": none
    /// but the last
    static let way = UserDefaults.standard.string(forKey: "swipeWay") ?? ""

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
        if SwipeProbe.way == "before", touches.contains(where: { $0.phase == .began }) {
            Thread.sleep(forTimeInterval: 0.8)
        }
        if SwipeProbe.way == "drop", !touches.isEmpty, touches.allSatisfy({ $0.phase == .moved }) { return }
        if SwipeProbe.way == "dropEarly", !touches.isEmpty,
            touches.allSatisfy({ $0.phase == .moved && $0.location(in: nil).x > 100 })
        {
            return
        }
        swipeSendEvent(event)
        // As a main thread busy while the finger moves
        if SwipeProbe.stall > 0, touches.contains(where: { $0.phase == .began }) {
            Thread.sleep(forTimeInterval: SwipeProbe.stall)
        }
    }
}

/// The row's button as it was before #419, or as it is
struct SwipeProbeStyle: ViewModifier {
    func body(content: Content) -> some View {
        if UserDefaults.standard.string(forKey: "rowStyle") == "plain" { content.buttonStyle(.plain) } else { content }
    }
}
