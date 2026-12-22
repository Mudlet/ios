import MudletCore
import MudletCoreTesting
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

    /// Lines from the game, each of its own length up to five rows of a phone's
    func lines(_ numbers: Range<Int>) {
        for number in numbers {
            let text = "Line \(number)" + String(repeating: " and on", count: number * 7 % 30)
            context.game.line(text, runs: [], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// Lines from the game of one link each, numbered as the line
    func linkedLines(_ numbers: Range<Int>) throws {
        try nameLinks(numbers, "first")
        for number in numbers {
            context.game.line(
                "A link", runs: [ColorRun(start: 0, length: 6, link: number)], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// The game's scripts give these links another tool tip
    func nameLinks(_ links: Range<Int>, _ tooltip: String) throws {
        let engine = try #require(context.game.engine as? FakeEngine)
        for link in links { engine.links[link] = ConsoleLink(tooltip: tooltip) }
        context.game.links.linksChanged([])
    }

    /// The link's tool tip as the engine last told the console; nil for one not asked about
    func told(_ link: Int) -> String? { context.game.links.info(link)?.tooltip }

    /// Scrolls back by hand, as far as a finger's drag goes
    func scrollBack(_ distance: CGFloat) async throws {
        let scroll = try await settled()
        scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentOffset.y - distance), animated: true)
    }

    /// The upper half of the console as it shows
    func upperHalf() async throws -> Data? {
        let scroll = try await settled()
        let size = CGSize(width: scroll.bounds.width, height: scroll.bounds.height / 2)
        return UIGraphicsImageRenderer(size: size).image { _ in
            window.drawHierarchy(
                in: window.bounds.offsetBy(dx: 0, dy: -scroll.convert(scroll.bounds, to: window).minY),
                afterScreenUpdates: true)
        }.pngData()
    }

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

/// The console follows the newest line to its end, whatever moves as it comes
@MainActor
@Suite(.serialized)
struct ConsoleFollowTests {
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
        let below = try await console.belowTheView()
        #expect(below < 24, "\(below) pt short")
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

    // The text above the end must stay as it is laid out, or what the player reads moves with it
    @Test func whatIsReadScrolledBackStaysAsLinesCome() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.lines(0..<250)
        try await console.scrollBack(1500)
        let read = try await console.upperHalf()
        #expect(try await console.belowTheView() > 1000, "not scrolled back")
        console.lines(250..<1500)
        #expect(try await console.upperHalf() == read)
    }

    // Each question waits for the engine on the main thread, but an answer missing has VoiceOver read a concealed link
    @Test func changedLinksAreAskedAboutAgainOnlyInView() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        #expect((1..<181).allSatisfy { console.told($0) == "first" })
        try console.nameLinks(1..<181, "second")
        _ = try await console.settled()
        #expect(console.told(180) == "second")
        #expect((1..<181).count { console.told($0) == "second" } < 90)
        #expect(console.told(1) == "first")
    }
}

@MainActor
struct ConsoleLinkAskingTests {
    @Test func aLineOutOfViewAsksWhereVoiceOverCouldReadAnOldAnswer() {
        #expect(ConsoleLineView.asks(inView: false, voiceOver: true, last: ConsoleLink()))
        #expect(ConsoleLineView.asks(inView: false, voiceOver: false, last: nil))
        #expect(!ConsoleLineView.asks(inView: false, voiceOver: false, last: ConsoleLink()))
        #expect(ConsoleLineView.asks(inView: true, voiceOver: false, last: ConsoleLink()))
    }
}

/// A blinking line pulses only while it is in view
@MainActor
struct ConsolePulseTests {
    @MainActor
    private final class Drawn {
        var times: [Int: Int] = [:]
    }

    @Test func aLineOutOfViewIsNotDrawnAgain() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let drawn = Drawn()
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        window.rootViewController = UIHostingController(
            rootView: ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<2) { line in
                        ConsolePulse { _ in
                            let _ = drawn.times[line, default: 0] += 1
                            Text(verbatim: "Line \(line)").frame(height: 1000, alignment: .top)
                        }
                    }
                }
            })
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: .milliseconds(500))
        drawn.times = [:]
        try await Task.sleep(for: .seconds(1))
        #expect(drawn.times[0, default: 0] >= 3, "the line in view")
        #expect(drawn.times[1, default: 0] == 0, "the line below it")
    }
}
