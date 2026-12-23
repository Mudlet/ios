import SwiftUI
import UIKit

/// Throwaway: how often each suspect ran, on the screen for a screenshot
@MainActor
enum ProbeCounts {
    static var counts: [String: Int] = [:]
    static var label: UILabel?
    static var timer: Timer?

    static func add(_ name: String) {
        counts[name, default: 0] += 1
        guard timer == nil else { return }
        let new = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { show() } }
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    static func animated(_ layer: CALayer, _ found: inout [String: Int]) {
        for key in layer.animationKeys() ?? [] {
            let owner = (layer.delegate.map { String(describing: type(of: $0)) } ?? "layer").prefix(40)
            let repeats = layer.animation(forKey: key)?.repeatCount ?? 0
            found["\(owner)|\(key.prefix(24))|\(repeats)", default: 0] += 1
        }
        for sub in layer.sublayers ?? [] { animated(sub, &found) }
    }

    static func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let made = label ?? UILabel()
        label = made
        made.numberOfLines = 0
        made.isAccessibilityElement = false
        made.isUserInteractionEnabled = false
        made.font = .monospacedSystemFont(ofSize: 8, weight: .regular)
        made.backgroundColor = .yellow
        made.textColor = .black
        if made.superview !== window { window.addSubview(made) }
        window.bringSubviewToFront(made)
        var found: [String: Int] = [:]
        for window in scenes.flatMap(\.windows) { animated(window.layer, &found) }
        made.text =
            (counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
            + found.sorted { $0.key < $1.key }.map { "* \($0.key) x\($0.value)" }).joined(separator: "\n")
        made.frame = CGRect(x: 4, y: 110, width: 300, height: 10)
        made.sizeToFit()
    }
}
