import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The console in a window of its own, over a fake game logged in to, in the space a screen's bars and keyboard leave
@MainActor
private final class HostedConsole {
    @MainActor @Observable
    final class Space {
        var keyboard: CGFloat = 0
    }

    private struct Screen: View {
        let context: UITestScreens.Context
        let space: Space
        @State private var atBottom = true

        var body: some View {
            ConsoleView(game: context.game, atBottom: $atBottom)
                .padding(.vertical, 100)
                .padding(.bottom, space.keyboard)
                .environment(context.engine)
        }
    }

    private let window: UIWindow
    private let context: UITestScreens.Context
    private let space = Space()

    /// height is the window's, the screen's by default
    init(height: CGFloat? = nil) async throws {
        context = try ScreenHost.context()
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        if let height { window.frame.size.height = height }
        window.rootViewController = UIHostingController(rootView: Screen(context: context, space: space))
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(200))
        context.game.engine.send("Ann")
        context.game.engine.sendHidden("secret")
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 55 lines of art that a phone wraps, in one batch, then a question and the prompt
    func burst() { context.game.engine.send("burst") }

    /// The keyboard opens, animated as the system's
    func openKeyboard() { withAnimation(.easeOut(duration: 0.25)) { space.keyboard = 290 } }

    /// The console's scroll view, once it has kept still for half a second
    func settled() async throws -> UIScrollView {
        let scroll = try #require(Self.scrollView(in: window), "the console has no scroll view")
        var last = (CGPoint.zero, CGSize.zero)
        var still = 0
        for _ in 0..<100 where still < 10 {
            try await Task.sleep(for: .milliseconds(50))
            let now = (scroll.contentOffset, scroll.contentSize)
            still = now == last ? still + 1 : 0
            last = now
        }
        return scroll
    }

    /// How far the text's end is below what shows
    func belowTheView() async throws -> CGFloat {
        let scroll = try await settled()
        return scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.maxY
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}

@Suite(.serialized) enum FollowVersions {}

extension FollowVersions {
    @MainActor
    @Suite(.serialized)
    struct ConsoleFollowTestsMain {
        init() {
            FollowProbe.variant = 0
            FollowProbe.scroll = .plain
            WholeLines.batch = 100
        }

        // A height guessed for the lines not laid out puts the text's end, which the console scrolls to, where it is not
        @Test func aBurstsHeightIsNotGuessed() async throws {
            // Tall enough to show every line, so each is laid out
            let tall = try await HostedConsole(height: 5000)
            defer { tall.close() }
            tall.burst()
            let height = try await tall.settled().contentSize.height
            let console = try await HostedConsole()
            defer { console.close() }
            console.burst()
            let measured = try await console.settled().contentSize.height
            #expect(abs(measured - height) < 2, "\(measured), and \(height) with every line laid out")
        }

        @Test(arguments: [0, 60, 150])
        func aBurstAsTheKeyboardOpensIsFollowed(afterMilliseconds delay: Int) async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            console.openKeyboard()
            try await Task.sleep(for: .milliseconds(delay))
            console.burst()
            #expect(try await console.belowTheView() < 24)
        }

        // Past the lines laid out whole, the older are let go
        @Test func burstAfterBurstIsFollowed() async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            for burst in 1...6 {
                console.burst()
                #expect(try await console.belowTheView() < 24, "burst \(burst)")
            }
        }
    }
}

extension FollowVersions {
    @MainActor
    @Suite(.serialized)
    struct ConsoleFollowTestsWholeAnimated {
        init() {
            FollowProbe.variant = 100
            FollowProbe.scroll = .plain
            WholeLines.batch = 100
        }

        // A height guessed for the lines not laid out puts the text's end, which the console scrolls to, where it is not
        @Test func aBurstsHeightIsNotGuessed() async throws {
            // Tall enough to show every line, so each is laid out
            let tall = try await HostedConsole(height: 5000)
            defer { tall.close() }
            tall.burst()
            let height = try await tall.settled().contentSize.height
            let console = try await HostedConsole()
            defer { console.close() }
            console.burst()
            let measured = try await console.settled().contentSize.height
            #expect(abs(measured - height) < 2, "\(measured), and \(height) with every line laid out")
        }

        @Test(arguments: [0, 60, 150])
        func aBurstAsTheKeyboardOpensIsFollowed(afterMilliseconds delay: Int) async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            console.openKeyboard()
            try await Task.sleep(for: .milliseconds(delay))
            console.burst()
            #expect(try await console.belowTheView() < 24)
        }

        // Past the lines laid out whole, the older are let go
        @Test func burstAfterBurstIsFollowed() async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            for burst in 1...6 {
                console.burst()
                #expect(try await console.belowTheView() < 24, "burst \(burst)")
            }
        }
    }
}

extension FollowVersions {
    @MainActor
    @Suite(.serialized)
    struct ConsoleFollowTestsFixed {
        init() {
            FollowProbe.variant = 100
            FollowProbe.scroll = .still
            WholeLines.batch = 100
        }

        // A height guessed for the lines not laid out puts the text's end, which the console scrolls to, where it is not
        @Test func aBurstsHeightIsNotGuessed() async throws {
            // Tall enough to show every line, so each is laid out
            let tall = try await HostedConsole(height: 5000)
            defer { tall.close() }
            tall.burst()
            let height = try await tall.settled().contentSize.height
            let console = try await HostedConsole()
            defer { console.close() }
            console.burst()
            let measured = try await console.settled().contentSize.height
            #expect(abs(measured - height) < 2, "\(measured), and \(height) with every line laid out")
        }

        @Test(arguments: [0, 60, 150])
        func aBurstAsTheKeyboardOpensIsFollowed(afterMilliseconds delay: Int) async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            console.openKeyboard()
            try await Task.sleep(for: .milliseconds(delay))
            console.burst()
            #expect(try await console.belowTheView() < 24)
        }

        // Past the lines laid out whole, the older are let go
        @Test func burstAfterBurstIsFollowed() async throws {
            let console = try await HostedConsole()
            defer { console.close() }
            for burst in 1...6 {
                console.burst()
                #expect(try await console.belowTheView() < 24, "burst \(burst)")
            }
        }
    }
}
