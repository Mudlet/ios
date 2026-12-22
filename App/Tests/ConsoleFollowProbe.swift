import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor @Observable
private final class ProbeSpace {
    var bottom: CGFloat = 0
    var top: CGFloat = 0
}

private struct ProbeConsole: View {
    let context: UITestScreens.Context
    let space: ProbeSpace
    @State private var atBottom = true

    var body: some View {
        ConsoleView(game: context.game, atBottom: $atBottom)
            .padding(.top, 100 + space.top)
            .padding(.bottom, 100 + space.bottom)
            .environment(context.engine)
    }
}

// PROBE, never merged
@MainActor
@Suite(.serialized)
struct ConsoleFollowProbe {
    enum Case: String, CaseIterable { case burstOnly, keyboardAfter, keyboardBefore, barsWithBurst, keyboardDown }

    private func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        for child in view.subviews { if let found = scrollView(in: child) { return found } }
        return nil
    }

    private func run(_ kind: Case, delay: Int, scene: UIWindowScene) async throws -> String {
        let context = try ScreenHost.context()
        let space = ProbeSpace()
        if kind == .keyboardDown { space.bottom = 290 }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.rootViewController = UIHostingController(rootView: ProbeConsole(context: context, space: space))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: .milliseconds(150))
        let engine = context.game.engine
        engine.send("Ann")
        engine.sendHidden("secret")
        func keyboard(_ up: Bool) { withAnimation(.easeOut(duration: 0.25)) { space.bottom = up ? 290 : 0 } }
        let wait = Duration.milliseconds(delay)
        switch kind {
        case .burstOnly:
            try await Task.sleep(for: wait)
            engine.send("burst")
        case .keyboardAfter:
            engine.send("burst")
            try await Task.sleep(for: wait)
            keyboard(true)
        case .keyboardBefore:
            keyboard(true)
            try await Task.sleep(for: wait)
            engine.send("burst")
        case .barsWithBurst:
            engine.send("burst")
            try await Task.sleep(for: wait)
            space.top = 44
        case .keyboardDown:
            engine.send("burst")
            try await Task.sleep(for: wait)
            keyboard(false)
        }
        let scroll = try #require(scrollView(in: window))
        var last = CGPoint.zero
        var quiet = 0
        for _ in 0..<60 where quiet < 12 {
            try await Task.sleep(for: .milliseconds(50))
            quiet = scroll.contentOffset == last ? quiet + 1 : 0
            last = scroll.contentOffset
        }
        let end = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
        let shown = scroll.convert(scroll.bounds, to: nil)
        let elements = ScreenAudit.elements(in: window)
        let inView = elements.filter { shown.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        let newest = inView.contains { $0.label.hasPrefix("Do you want") }
        let state = newest ? "good" : inView.isEmpty ? "BLANK" : "SHORT"
        return
            "\(state) gap=\(Int(end - scroll.contentOffset.y)) h=\(Int(scroll.contentSize.height)) of=\(elements.count)"
    }

    @Test(arguments: [0, 100, 50])
    func follow(_ variant: Int) async throws {
        let automation = try #require(ScreenHost.automation)
        automation.set(1)
        defer { automation.set(0) }
        let before = FollowProbe.variant
        FollowProbe.variant = variant
        if variant > 0 { WholeLines.batch = variant }
        defer { FollowProbe.variant = before }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        var counts: [String: Int] = [:]
        var heights: [String: Set<String>] = [:]
        let start = Date.now
        var rounds = 0
        while Date.now.timeIntervalSince(start) < 200 {
            rounds += 1
            for kind in Case.allCases {
                for delay in [0, 10, 25, 50, 100, 200] {
                    let result = try await run(kind, delay: delay, scene: scene)
                    let state = String(result.prefix { $0 != " " })
                    counts["\(kind) \(state)", default: 0] += 1
                    heights["\(kind)", default: []].insert(String(result.split(separator: " ")[2]))
                    if state != "good" { print("PROBEIN v\(variant) \(kind) delay=\(delay) \(result)") }
                }
            }
        }
        print("PROBEIN v\(variant) rounds=\(rounds) \(counts.sorted { $0.key < $1.key })")
        print("PROBEIN v\(variant) heights \(heights.mapValues { $0.sorted() })")
        Issue.record("the probe's logs are kept only from a failed run")
    }
}
