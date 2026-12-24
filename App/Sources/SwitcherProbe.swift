import SwiftUI
import UIKit

@MainActor
enum SwitcherProbe {
    static let fix = UserDefaults.standard.string(forKey: "switcherFix") ?? "none"

    static func trace(_ what: String) {
        let line = "\(Date().timeIntervalSince1970) \(what)\n"
        let file = URL(fileURLWithPath: "/tmp/switcher-trace.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }

    static func responder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for part in view.subviews { if let one = responder(in: part) { return one } }
        return nil
    }

    static func resign() { windows.forEach { responder(in: $0)?.resignFirstResponder() } }

    static func state() -> String {
        let holders = windows.compactMap { responder(in: $0) }.map { "\(type(of: $0))".prefix(50) }
        let item = windows.first?.windowScene?.focusSystem?.focusedItem
        let cell = (item as? UICollectionViewCell).map { _ in " cell" } ?? ""
        return "responder \(holders) focus \(item.map { "\(type(of: $0))".prefix(60) } ?? "none")\(cell)"
    }

    static func watch() {
        var last = ""
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let now = state()
                if now != last { trace(now) }
                last = now
            }
        }
    }
}
