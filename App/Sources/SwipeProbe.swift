import SwiftUI
import UIKit

/// What a window was sent of each touch, kept in memory and written to the Mac's disk half a second after its end
@MainActor
enum SwipeProbe {
    fileprivate static var lines: [String] = []
    fileprivate static var began = 0.0
    fileprivate static var from = CGPoint.zero
    /// How far the last touch went from where it began
    fileprivate static var travel = 0.0

    static func start() {
        if let a = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
            let b = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.swipeSendEvent(_:)))
        {
            method_exchangeImplementations(a, b)
        }
        stall()
    }

    /// While the test asks for it, the app is busy for 700 ms of every second, so that a swipe can come while it is
    private static func stall() {
        let asked = FileManager.default.fileExists(atPath: "/tmp/swipe-stall")
        if asked { Thread.sleep(forTimeInterval: 0.7) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (asked ? 0.3 : 0.1)) { stall() }
    }

    /// The cells of the app's lists that a swipe has open
    static var swiped: Int {
        func cells(_ view: UIView) -> [UICollectionViewCell] {
            ((view as? UICollectionView)?.visibleCells ?? []) + view.subviews.flatMap(cells)
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .flatMap(cells).filter { $0.configurationState.isSwiped }.count
    }

    /// Whether the row's action goes on
    static func row() -> Bool {
        note("ROW,swiped\(swiped),travel\(Int(travel))")
        return travel < 20 || UserDefaults.standard.string(forKey: "rowStyle") != "guard"
    }

    static func note(_ what: String) { lines.append("\(Int((CACurrentMediaTime() - began) * 1000))ms:\(what)") }

    fileprivate static func write() {
        try? Data(lines.joined(separator: " ").utf8).write(to: URL(fileURLWithPath: "/tmp/swipe-trace.log"))
    }
}

extension UIWindow {
    @objc fileprivate func swipeSendEvent(_ event: UIEvent) {
        let touches = event.type == .touches ? Array(event.allTouches ?? []) : []
        for touch in touches where touch.phase != .stationary {
            if touch.phase == .began {
                SwipeProbe.lines = []
                SwipeProbe.began = CACurrentMediaTime()
            }
            let late = Int((ProcessInfo.processInfo.systemUptime - touch.timestamp) * 1000)
            let at = touch.location(in: nil)
            if touch.phase == .began {
                SwipeProbe.from = at
                SwipeProbe.travel = 0
            }
            SwipeProbe.travel = max(SwipeProbe.travel, hypot(at.x - SwipeProbe.from.x, at.y - SwipeProbe.from.y))
            SwipeProbe.note(
                "\(touch.phase.rawValue)@\(Int(at.x)),\(Int(at.y))x\(event.coalescedTouches(for: touch)?.count ?? 0)late\(late)")
        }
        let before = touches.flatMap { $0.gestureRecognizers ?? [] }
        swipeSendEvent(event)
        guard touches.contains(where: { $0.phase == .ended || $0.phase == .cancelled }) else { return }
        for one in before where one.state != .possible && one.state != .failed {
            SwipeProbe.note("\(type(of: one))=\(one.state.rawValue)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { SwipeProbe.write() }
    }
}

/// The row's button as it was before #419, or as it is
struct SwipeProbeStyle: ViewModifier {
    func body(content: Content) -> some View {
        if UserDefaults.standard.string(forKey: "rowStyle") == "plain" { content.buttonStyle(.plain) } else { content }
    }
}
