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
        let whole = ConsoleProbe.wholeLines
        @State private var atBottom = true

        var body: some View {
            Group {
                if whole {
                    ConsoleView(game: context.game, atBottom: $atBottom)
                } else {
                    MainConsoleView(game: context.game, atBottom: $atBottom)
                }
            }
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

    var blinks: Bool { context.game.blinkText }

    func blinking(_ count: Int) throws {
        let engine = try #require(context.game.engine as? FakeEngine)
        engine.configValues[AppSetting.blinkText.key] = .bool(true)
        context.game.readSettings()
        for number in 0..<count {
            let text = "Line \(number) blinks"
            context.game.line(
                text, runs: [ColorRun(start: 0, length: 8, attributes: .blink)],
                isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// The longest and the mean milliseconds a step of a pinch and one of a change of width take
    func resizing() -> String {
        var steps: [Double] = []
        for step in 0..<20 {
            let start = ContinuousClock.now
            context.engine.settings[AppSetting.textSize] = 12 + step % 8
            CATransaction.flush()
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
            steps.append((ContinuousClock.now - start) / .milliseconds(1))
        }
        var widths: [Double] = []
        for step in 0..<20 {
            let start = ContinuousClock.now
            window.frame.size.width = CGFloat(300 + step * 4)
            CATransaction.flush()
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
            widths.append((ContinuousClock.now - start) / .milliseconds(1))
        }
        func told(_ times: [Double]) -> String {
            "mean \(Int(times.reduce(0, +) / Double(times.count))) max \(Int(times.max() ?? 0))"
        }
        return "text size \(told(steps)), width \(told(widths))"
    }

    /// How short of the end, how tall, the same 3 s later, and whether the newest line is in view, read by accessibility
    func measured() async throws -> String {
        let below = try await belowTheView()
        let scroll = try await settled()
        let height = scroll.contentSize.height
        try await Task.sleep(for: .seconds(2))
        let later = try await belowTheView()
        let laterHeight = scroll.contentSize.height
        let automation = try #require(ScreenHost.automation)
        automation.set(1)
        defer { automation.set(0) }
        try await Task.sleep(for: .milliseconds(100))
        let shown = scroll.convert(scroll.bounds, to: nil)
        let newest = ScreenAudit.elements(in: window).contains {
            $0.label.hasPrefix("Do you want") && shown.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
        }
        let read = try await belowTheView()
        return
            "below \(Int(below)) h \(Int(height)), later \(Int(later)) h \(Int(laterHeight)), newest \(newest), read below \(Int(read))"
    }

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
}

@MainActor
@Suite(.serialized)
struct ConsoleCostProbe {
    @Test(arguments: [false, true]) func asTheKeyboardOpens(whole: Bool) async throws {
        ConsoleProbe.wholeLines = whole
        defer { ConsoleProbe.wholeLines = true }
        var told: [String] = []
        for _ in 0..<8 {
            for delay in [0, 60, 150] {
                let console = try await HostedConsole()
                console.openKeyboard()
                try await Task.sleep(for: .milliseconds(delay))
                console.burst()
                told.append("whole \(whole) delay \(delay): \(try await console.measured())")
                console.close()
            }
        }
        Issue.record("PROBE \(told.joined(separator: "\nPROBE "))")
    }

    @Test func resizing() async throws {
        defer { ConsoleProbe.wholeLines = true }
        for round in 0..<3 {
            for whole in [false, true] {
                ConsoleProbe.wholeLines = whole
                let console = try await HostedConsole()
                console.lines(0..<5199)
                _ = try await console.settled()
                Issue.record("PROBE round \(round) whole \(whole) resizing: \(console.resizing())")
                console.close()
            }
        }
    }

    @Test func blinking() async throws {
        func cpu() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1000
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1000
        }
        defer {
            ConsoleProbe.wholeLines = true
            ConsoleProbe.pausesOffScreen = false
        }
        for round in 0..<3 {
            for (whole, pauses) in [(false, false), (true, false), (true, true)] {
                ConsoleProbe.wholeLines = whole
                ConsoleProbe.pausesOffScreen = pauses
                let console = try await HostedConsole()
                try console.blinking(199)
                _ = try await console.settled()
                let (drawn, used) = (ConsoleProbe.drawn, cpu())
                try await Task.sleep(for: .seconds(5))
                Issue.record(
                    "PROBE round \(round) whole \(whole) pauses \(pauses) on \(console.blinks): drawn \(ConsoleProbe.drawn - drawn), cpu \(Int(cpu() - used)) ms"
                )
                console.close()
            }
        }
    }
}
