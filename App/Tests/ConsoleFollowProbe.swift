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
    enum Case: String, CaseIterable {
        case burstOnly, keyboardAfter, keyboardBefore, barsWithBurst, keyboardDown, keyboardFlap
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        for child in view.subviews { if let found = scrollView(in: child) { return found } }
        return nil
    }

    private func run(_ kind: Case, delay: Int, scene: UIWindowScene) async throws -> String {
        FollowProbe.trace = []
        FollowProbe.start = .now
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
        case .keyboardFlap:
            keyboard(true)
            try await Task.sleep(for: .milliseconds(300))
            keyboard(false)
            try await Task.sleep(for: wait)
            keyboard(true)
            space.top = 44
            engine.send("burst")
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
        let mark = Date.now
        let elements = ScreenAudit.elements(in: window)
        let inView = elements.filter { shown.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        let newest = inView.contains { $0.label.hasPrefix("Do you want") }
        let state = newest ? "good" : inView.isEmpty ? "BLANK" : "SHORT"
        return
            "\(state) gap=\(Int(end - scroll.contentOffset.y)) h=\(Int(scroll.contentSize.height)) of=\(elements.count) read=\(Int(Date.now.timeIntervalSince(mark) * 1000))ms"
    }

    @Test(arguments: FollowProbe.Scroll.allCases) func mainsLayout(_ way: FollowProbe.Scroll) async throws {
        try await follow(0, way)
    }

    @Test(arguments: FollowProbe.Scroll.allCases) func wholeLayout(_ way: FollowProbe.Scroll) async throws {
        try await follow(100, way)
    }

    private func follow(_ variant: Int, _ way: FollowProbe.Scroll) async throws {
        let automation = try #require(ScreenHost.automation)
        automation.set(1)
        defer { automation.set(0) }
        let before = FollowProbe.variant
        FollowProbe.variant = variant
        FollowProbe.scroll = way
        if variant > 0 { WholeLines.batch = variant }
        defer {
            FollowProbe.variant = before
            FollowProbe.scroll = .plain
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        var counts: [String: Int] = [:]
        var traced: [String: Int] = [:]
        let start = Date.now
        var rounds = 0
        while Date.now.timeIntervalSince(start) < 150 {
            rounds += 1
            // A busy device, on every other round
            let load =
                rounds.isMultiple(of: 2) ? (0..<4).map { _ in Thread { while !Thread.current.isCancelled {} } } : []
            load.forEach { $0.start() }
            defer { load.forEach { $0.cancel() } }
            for kind in Case.allCases {
                for delay in [0, 16, 60, 150] {
                    let result = try await run(kind, delay: delay, scene: scene)
                    let state = String(result.prefix { $0 != " " })
                    let key = "\(kind) \(load.isEmpty ? "idle" : "busy") \(state)"
                    counts[key, default: 0] += 1
                    if state != "good" || rounds == 1 && delay == 16 {
                        traced[key, default: 0] += 1
                        if traced[key, default: 0] <= 2 {
                            print("PROBEIN v\(variant) \(way.rawValue) \(key) delay=\(delay) \(result)")
                            print("TRACEIN \(FollowProbe.trace.suffix(70).joined(separator: " | "))")
                        }
                    }
                }
            }
        }
        print(
            "PROBEIN v\(variant) \(way.rawValue) rounds=\(rounds) "
                + counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
        Issue.record("the probe's logs are kept only from a failed run")
    }
}
