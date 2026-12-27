import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// Waits until it holds, as the simulator stops for seconds at a time on CI
@MainActor
func until(_ what: Comment, _ holds: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(30)
    while !holds() {
        try #require(ContinuousClock.now < end, what)
        try await Task.sleep(for: .milliseconds(50))
    }
}

/// The frames the screen has shown: none while the simulator stands still
@MainActor
private final class Frames: NSObject {
    private(set) var shown = 0
    private var link: CADisplayLink?

    override init() {
        super.init()
        link = CADisplayLink(target: self, selector: #selector(count))
        link?.add(to: .main, forMode: .common)
    }

    /// The link holds this until then
    func stop() { link?.invalidate() }

    @objc private func count() { shown += 1 }
}

/// The console in a window of its own, over a fake game logged in to, in the space a screen's bars and keyboard leave
@MainActor
private final class HostedConsole {
    @MainActor @Observable
    final class Space {
        var keyboard: CGFloat = 0
        /// Whether this game shows, rather than another in its place
        var shown = true
        var searchFound: Int?
        var jumpRequests = 0
    }

    private struct Screen: View {
        let context: UITestScreens.Context
        let space: Space
        @State private var atBottom = true

        var body: some View {
            // As the game screen, which gives the console other actions each time it is made
            let _ = context.game.statuses["health"]
            if space.shown {
                ConsoleView(
                    game: context.game, place: context.kept.place, atBottom: $atBottom,
                    jumpRequests: space.jumpRequests,
                    searchFound: space.searchFound,
                    searchSteps: space.searchFound ?? 0,
                    lineActions: ConsoleLineActions(search: endSearch)
                )
                .padding(.vertical, 100)
                .padding(.bottom, space.keyboard)
                .environment(context.engine)
            }
        }

        // This view's own, as the game screen's are, which SwiftUI takes for others each time the view is made
        private func endSearch() { space.searchFound = nil }
    }

    private let window: UIWindow
    private let context: UITestScreens.Context
    private let space = Space()
    private let frames = Frames()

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
        frames.stop()
    }

    /// Another game's console takes this one's place, or this one's comes back
    func show(_ shown: Bool) async throws {
        space.shown = shown
        try await until("the console \(shown ? "is not back" : "is still there")") {
            (Self.scrollView(in: window) != nil) == shown
        }
    }

    /// The size the game has been told its screen has
    var screenSize: Size? { (context.game.engine as? FakeEngine)?.screenSize }

    func choose(_ font: ConsoleFontChoice) { context.engine.fonts.choose(font) }

    /// A search finds the line, which scrolls to it
    func find(_ line: Int) { space.searchFound = line }

    /// The player goes to the newest line
    func jumpToNewest() { space.jumpRequests += 1 }

    /// A script clears the console
    func clear() { context.game.cleared() }

    var following: Bool { context.kept.place.following }

    /// The lines that came since the player scrolled back, as Jump to newest counts them
    var unseen: Int { context.kept.place.unseen(linesAdded: context.game.linesAdded) }

    /// 55 lines of art that a phone wraps, in one batch, then a question and the prompt
    func burst() { context.game.engine.send("burst") }

    /// Lines of a fight, in the colours of one
    func fight(_ numbers: Range<Int>) {
        for number in numbers {
            let text = "You hit the city guard with your steel longsword for \(number % 97) damage."
            context.game.line(
                text,
                runs: [
                    ColorRun(start: 0, length: 8, fg: 2), ColorRun(start: 8, length: 14, fg: 11),
                    ColorRun(start: 22, length: text.utf16.count - 22, fg: 7),
                ], isPrompt: false, time: 0, lineId: Int64(number))
        }
    }

    func status(_ name: String, _ value: String) { context.game.status(name, value: value) }

    /// Lines from the game of one link each, numbered as the line
    func linkedLines(_ numbers: Range<Int>) throws {
        try nameLinks(numbers, "first")
        for number in numbers {
            context.game.line(
                "A link", runs: [ColorRun(start: 0, length: 6, link: number)], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// Text from the game, every third line of which wraps over several rows
    func unevenLines(_ count: Int) {
        for number in 1...count {
            let text = "Line \(number)" + (number % 3 == 0 ? String(repeating: " and more of it", count: 20) : "")
            context.game.line(text, runs: [], isPrompt: false, time: 0, lineId: 0)
        }
    }

    /// The line at the top of the view, by its id
    var top: Int? { context.kept.place.top(clears: context.game.clears) }

    /// The game's scripts give these links another tool tip
    func nameLinks(_ links: Range<Int>, _ tooltip: String) throws {
        let engine = try #require(context.game.engine as? FakeEngine)
        for link in links { engine.links[link] = ConsoleLink(tooltip: tooltip) }
        context.game.links.linksChanged([])
    }

    /// The link's tool tip as the engine last told the console; nil for one not asked about
    func told(_ link: Int) -> String? { context.game.links.info(link)?.tooltip }

    /// The keyboard opens, animated as the system's
    func openKeyboard() { withAnimation(.easeOut(duration: 0.25)) { space.keyboard = 290 } }

    /// The console's scroll view, once it has kept still for half a second of the frames shown
    func settled() async throws -> UIScrollView {
        try await until("the console has no scroll view") { Self.scrollView(in: window) != nil }
        let scroll = try #require(Self.scrollView(in: window))
        var last = (CGPoint.zero, CGSize.zero)
        var still = 0
        var seen = frames.shown
        try await until("the console does not come to rest") {
            guard frames.shown > seen else { return false }
            seen = frames.shown
            let now = (scroll.contentOffset, scroll.contentSize)
            still = now == last ? still + 1 : 0
            last = now
            return still == 10
        }
        return scroll
    }

    /// Until the screen has shown what changed: the frame under way may have been made before it
    func shown() async throws {
        let from = frames.shown
        try await until("the screen shows no frames") { frames.shown >= from + 3 }
    }

    /// The console's text moves down by this much, as under a finger
    func scrollBack(by distance: CGFloat) throws {
        let scroll = try #require(Self.scrollView(in: window))
        scroll.contentOffset.y -= distance
    }

    /// Where the console shows no text, from 0 at its top to 1 at its bottom: the longest stretch from top to bottom
    /// with nothing but the background
    func emptyStretch() throws -> CGFloat {
        let scroll = try #require(Self.scrollView(in: window))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let area = scroll.convert(scroll.bounds, to: window)
        let image = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        let drawn = try #require(image.cgImage)
        let (width, height) = (drawn.width, drawn.height)
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        var (empty, longest) = (0, 0)
        for row in 0..<height {
            let text = (0..<width).contains { x in
                let at = (row * width + x) * 4
                return max(pixels[at], pixels[at + 1], pixels[at + 2]) > 60
            }
            empty = text ? 0 : empty + 1
            longest = max(longest, empty)
        }
        return CGFloat(longest) / CGFloat(height)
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

    @Test func aGameSwitchedBackToIsWhereThePlayerScrolledBackTo() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        console.find(60)
        let left = try await console.settled().contentOffset.y
        let below = try await console.belowTheView()
        #expect(below > 500, "scrolled back")
        try await console.show(false)
        try console.linkedLines(181..<201)
        try await console.show(true)
        let back = try await console.settled().contentOffset.y
        // The line at the top was in part above the view: it comes back whole
        #expect(abs(back - left) < 30, "\(back), and \(left) when left")
        #expect(console.unseen == 20)
    }

    @Test func aGameSwitchedBackToFollowsTheNewestLineIfThePlayerDid() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        try await console.show(false)
        try console.linkedLines(181..<201)
        try await console.show(true)
        let below = try await console.belowTheView()
        #expect(below < 24, "\(below) pt short")
        #expect(console.unseen == 0)
    }

    // The heights guessed for lines not laid out put one far away where it is not
    @Test(arguments: [2, 1000, 5000])
    func aSearchScrollsToTheLineFoundInALongGame(_ line: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(line)
        _ = try await console.settled()
        let top = try #require(console.top, "nothing at the top")
        #expect(top <= line && line < top + 40, "\(line) was found, and \(top) is at the top")
        #expect(!console.following)
    }

    @Test func aGameClearedAsASearchScrollsIsAtItsNewestLine() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(2)
        try await Task.sleep(for: .milliseconds(20))
        console.clear()
        try await Task.sleep(for: .milliseconds(20))
        console.unevenLines(200)
        #expect(try await console.belowTheView() < 24)
        #expect(console.following)
    }

    @Test func aGameLeftAsASearchScrollsIsAtTheLineFound() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.unevenLines(6000)
        _ = try await console.settled()
        console.find(2000)
        try await Task.sleep(for: .milliseconds(20))
        try await console.show(false)
        try await console.show(true)
        _ = try await console.settled()
        let top = try #require(console.top, "nothing at the top")
        #expect(top <= 2000 && 2000 < top + 40, "\(top) is at the top")
    }

    // The lines that came while the player was scrolled back are not laid out as they jump
    @Test(arguments: [20, 500])
    func aJumpToTheNewestGoesPastTheLinesThatCameSince(_ came: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<2000)
        _ = try await console.settled()
        console.find(1000)
        _ = try await console.settled()
        console.fight(2000..<2000 + came)
        #expect(try await console.belowTheView() > 500, "scrolled back")
        console.jumpToNewest()
        #expect(try await console.belowTheView() < 24)
        #expect(console.following)
    }

    @Test func aConsoleScrolledThroughInAFightShowsItsText() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<10_000)
        _ = try await console.settled()
        console.find(5000)
        _ = try await console.settled()
        var next = 10_000
        for _ in 0..<20 {
            try console.scrollBack(by: 300)
            console.fight(next..<next + 3)
            next += 3
            try await console.shown()
            let empty = try console.emptyStretch()
            #expect(empty < 0.1, "\(empty) of the console is empty")
        }
        #expect(!console.following)
    }

    // Once with all of its text in view, once with more than fits
    @Test(arguments: [184, 281])
    func aGameClearedWhileAwayIsAtItsNewestLine(upTo end: Int) async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<181)
        _ = try await console.settled()
        console.find(60)
        #expect(try await console.belowTheView() > 500, "scrolled back")
        try await console.show(false)
        console.clear()
        try console.linkedLines(181..<end)
        try await console.show(true)
        #expect(try await console.belowTheView() < 24)
        #expect(console.following)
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

/// The console draws in the font chosen, and tells the game the columns that fit in it
@MainActor
@Suite(.serialized)
struct ConsoleFontPickedTests {
    @Test func aFontPickedDrawsTheConsoleAtOnceAndTellsTheGameTheColumnsThatFitInIt() async throws {
        let console = try await HostedConsole()
        defer { console.close() }
        try console.linkedLines(1..<11)
        try await until("the game is told no size") { (console.screenSize?.width ?? 0) > 0 }
        let device = try #require(console.screenSize)
        let height = try await console.settled().contentSize.height

        console.choose(.ubuntuMono)
        // Half as wide as high, where the device's is three fifths
        try await until("no more columns fit") { (console.screenSize?.width ?? 0) > device.width * 11 / 10 }
        #expect(try await console.settled().contentSize.height < height)

        console.choose(.device)
        try await until("the device's font is not back") { console.screenSize == device }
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

/// What a console that keeps many lines draws as the game goes on
@MainActor
@Suite(.serialized)
struct ConsoleDrawingTests {
    /// How many lines are drawn as change is shown: the least of ten, as other suites' tests draw lines of theirs between
    private static func drawn(in console: HostedConsole, by change: () -> Void) async throws -> Int {
        var least = Int.max
        for _ in 0..<10 {
            let before = ConsoleLineView.drawings
            change()
            try await console.shown()
            least = min(least, ConsoleLineView.drawings - before)
        }
        Issue.record("PROBE DRAWN main \(ConsoleView.probeAsOnMain): \(least)")
        return least
    }

    // In a fight a game sends some thirty lines a second, and 10,000 are kept: where each line drew those before it
    // again, the app stood still for as long as the fight went on
    @Test(arguments: [false, true]) func aLineFromTheGameIsDrawnAlone(asOnMain: Bool) async throws {
        ConsoleView.probeAsOnMain = asOnMain
        defer { ConsoleView.probeAsOnMain = false }
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<500)
        _ = try await console.settled()
        var next = 500
        let drawn = try await Self.drawn(in: console) {
            console.fight(next..<next + 1)
            console.status("health", "\(next)")
            next += 1
        }
        // Itself, and one more that leaves the newest, which are laid out whole
        #expect((1..<10).contains(drawn), "\(drawn) lines drawn for one")
    }

    // The time of the main thread and not the clock's, which has the Mac's other work in it
    @Test(arguments: [false, true]) func aLineCostsNoMoreTheMoreAreKept(asPartOne: Bool) async throws {
        ConsoleView.probeAsPartOne = asPartOne
        defer { ConsoleView.probeAsPartOne = false }
        var costs: [Double] = []
        for kept in [1000, 10_000] {
            let console = try await HostedConsole()
            defer { console.close() }
            console.fight(0..<kept)
            _ = try await console.settled()
            var least = Double.infinity
            for next in kept..<kept + 20 {
                let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                console.fight(next..<next + 1)
                try await console.shown()
                least = min(least, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1e6)
            }
            costs.append(least)
        }
        Issue.record("PROBE COST part one \(asPartOne): \(costs)")
        #expect(costs[1] < 2 * costs[0], "\(costs[1]) ms with 10,000 kept, \(costs[0]) with 1,000")
    }

    @Test(arguments: [false, true]) func aStatusFromTheGameDrawsNoLine(asOnMain: Bool) async throws {
        ConsoleView.probeAsOnMain = asOnMain
        defer { ConsoleView.probeAsOnMain = false }
        let console = try await HostedConsole()
        defer { console.close() }
        console.fight(0..<500)
        _ = try await console.settled()
        var lag = 0
        let drawn = try await Self.drawn(in: console) {
            lag += 1
            console.status("lag", "\(lag)")
        }
        #expect(drawn == 0)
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
        // The line below is drawn too until it is known to be out of view
        for _ in 0..<2 {
            drawn.times = [:]
            try await until("the line in view is not drawn again") { drawn.times[0, default: 0] >= 5 }
        }
        #expect(drawn.times[1, default: 0] == 0, "the line below it")
    }
}
